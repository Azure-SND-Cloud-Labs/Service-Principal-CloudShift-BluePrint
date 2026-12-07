<#
.SYNOPSIS
  Menu unico do CloudShift Blueprint: 1) criar o service principal SOMENTE LEITURA, 2) gerar o certificado (.pfx).

.DESCRIPTION
  Junta, num so script interativo, o que fazem New-PlannerServicePrincipal.ps1 e New-PlannerCertificate.ps1
  (os originais da pasta scripts/ nao foram alterados). Usa o Azure CLI.

  Opcao 1 - Criar service principal
    Cria (ou reutiliza) o App Registration, gera o client secret, atribui as roles do Azure e, conforme o modelo
    escolhido, as 34 permissoes do Microsoft Graph (com consentimento) e o certificado.
  Opcao 2 - Gerar certificado
    Para um service principal que ja existe: gera o .pfx, envia a parte publica ao app, concede
    Exchange.ManageAsApp e atribui o papel Global Reader. Serve tambem para renovar o certificado.

  Quem executa precisa de: permissao para registrar apps no Entra ID, 'Owner' ou 'User Access Administrator'
  no escopo e, para Graph/Exchange/Global Reader, Global Administrator ou Privileged Role Administrator.
  Nenhuma permissao de escrita e concedida ao service principal.

.EXAMPLE
  az login --tenant <tenant-id>
  ./Manage-PlannerServicePrincipal.ps1
#>
[CmdletBinding()]
param(
    [string] $DisplayName = "sp-cloudshift-blueprint-reader",
    [string] $TargetRegion = "Brazil South"
)

$ErrorActionPreference = "Stop"

# Permissoes de APLICATIVO do Microsoft Graph usadas pelo planner (todas de leitura)
$GraphPerms = @(
    "Application.Read.All", "Domain.Read.All", "Organization.Read.All", "OnPremDirectorySynchronization.Read.All", "Synchronization.Read.All",
    "OrganizationalBranding.Read.All", "Policy.Read.All", "Directory.Read.All",
    "RoleManagement.Read.Directory", "RoleManagementPolicy.Read.Directory", "User.Read.All", "AuditLog.Read.All", "UserAuthenticationMethod.Read.All",
    "EntitlementManagement.Read.All", "IdentityRiskyUser.Read.All", "IdentityRiskEvent.Read.All", "DirectoryRecommendations.Read.All",
    "Policy.Read.DeviceConfiguration",
    "DeviceManagementConfiguration.Read.All", "DeviceManagementApps.Read.All", "DeviceManagementServiceConfig.Read.All",
    "DeviceManagementManagedDevices.Read.All", "DeviceManagementRBAC.Read.All",
    "SecurityEvents.Read.All", "SecurityIncident.Read.All", "SecurityAlert.Read.All",
    "AccessReview.Read.All", "IdentityRiskyServicePrincipal.Read.All", "AttackSimulation.Read.All", "NetworkAccess.Read.All", "NetworkAccessPolicy.Read.All", "SecurityIdentitiesSensors.Read.All", "SecurityIdentitiesHealth.Read.All", "AgentIdentity.Read.All"
)
$GraphApp = "00000003-0000-0000-c000-000000000000"
$ExchangeApp = "00000002-0000-0ff1-ce00-000000000000"      # Office 365 Exchange Online
$GlobalReader = "f2ef992c-3afb-46b9-b7cf-a126ee74c451"      # papel 'Global Reader' do Entra ID
$GraphUri = "https://graph.microsoft.com/v1.0"
$LegacyName = "sp-azure-migration-planner-reader"
$script:PermLog = New-Object System.Collections.ArrayList
$script:GlobalReaderStatus = ""

# ---------------------------------------------------------------- funcoes comuns
function Invoke-Az {
    $out = & az @args
    if ($LASTEXITCODE -ne 0) { throw "Falha: az $($args -join ' ')" }
    return $out
}

function New-RandomPassword {
    $bytes = New-Object byte[] 18
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return ([Convert]::ToBase64String($bytes) -replace '[+/=]', 'x')
}

function Read-Default([string] $Prompt, [string] $Default) {
    $v = Read-Host "$Prompt [$Default]"
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default }
    return $v.Trim()
}

# Concede permissoes de APLICATIVO de uma API (Graph, Exchange) ao service principal, com consentimento do administrador.
function Grant-AppPermissions([string] $AppId, [string] $SpId, [string] $ResourceAppId, [string[]] $Names, [string] $Label) {
    $resSp = & az ad sp show --id $ResourceAppId --query id -o tsv 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $resSp) {
        Write-Warning "$Label nao esta disponivel neste tenant - permissoes ignoradas."
        foreach ($p in $Names) { [void]$script:PermLog.Add([pscustomobject]@{ Api = $Label; Name = $p; Status = "Indisponivel no tenant" }) }
        return
    }
    $appRoles = Invoke-Az ad sp show --id $ResourceAppId --query "appRoles[].{value:value,id:id}" -o json | ConvertFrom-Json
    $have = @(& az rest --method GET --uri "$GraphUri/servicePrincipals/$SpId/appRoleAssignments" --query "value[].appRoleId" -o tsv 2>$null)
    $tmp = New-TemporaryFile
    try {
        foreach ($p in $Names) {
            $rid = ($appRoles | Where-Object value -eq $p | Select-Object -First 1).id
            if (-not $rid) {
                Write-Warning "Permissao '$p' nao encontrada em $Label - ignorada."
                [void]$script:PermLog.Add([pscustomobject]@{ Api = $Label; Name = $p; Status = "Nao encontrada" }); continue
            }
            & az ad app permission add --id $AppId --api $ResourceAppId --api-permissions "$rid=Role" -o none 2>$null
            if ($have -contains $rid) {
                Write-Host "  [ok] $p (ja concedida)"
                [void]$script:PermLog.Add([pscustomobject]@{ Api = $Label; Name = $p; Status = "Concedida (ja existia)" }); continue
            }
            # corpo em arquivo: evita problemas de aspas do PowerShell ao passar JSON para o az
            @{ principalId = $SpId; resourceId = $resSp; appRoleId = $rid } | ConvertTo-Json -Compress | Set-Content -Path $tmp -Encoding ascii
            & az rest --method POST --uri "$GraphUri/servicePrincipals/$SpId/appRoleAssignments" `
                --headers "Content-Type=application/json" --body "@$tmp" -o none 2>$null
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  [ok] $p" -ForegroundColor Green
                [void]$script:PermLog.Add([pscustomobject]@{ Api = $Label; Name = $p; Status = "Concedida" })
            } else {
                Write-Warning "$p - sem consentimento (precisa de Global Administrator ou Privileged Role Administrator)."
                [void]$script:PermLog.Add([pscustomobject]@{ Api = $Label; Name = $p; Status = "Sem consentimento" })
            }
        }
    } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
}

# Gera o .pfx, envia a parte publica ao app, concede Exchange.ManageAsApp e atribui Global Reader.
function New-PlannerCertificate([string] $AppId, [string] $SpId, [string] $Name, [string] $Path, [string] $Password, [int] $Months, [bool] $NoPassword = $false) {
    $pfxFile = [IO.Path]::GetFullPath($Path)
    if ($NoPassword) { $Password = "" }
    elseif (-not $Password) { $Password = New-RandomPassword }
    $notAfter = (Get-Date).AddMonths($Months)
    Write-Host "Gerando certificado autoassinado (valido ate $($notAfter.ToString('yyyy-MM-dd')))..."
    if ($PSVersionTable.PSEdition -eq "Desktop") {
        # Windows PowerShell 5.1: gera no repositorio do usuario, exporta e remove de la
        $c = New-SelfSignedCertificate -Subject "CN=$Name" -CertStoreLocation Cert:\CurrentUser\My -KeyExportPolicy Exportable `
            -KeySpec Signature -KeyLength 2048 -KeyAlgorithm RSA -HashAlgorithm SHA256 -NotAfter $notAfter
        if ($NoPassword) { [IO.File]::WriteAllBytes($pfxFile, $c.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pfx)) }   # sem senha
        else { Export-PfxCertificate -Cert $c -FilePath $pfxFile -Password (ConvertTo-SecureString $Password -AsPlainText -Force) | Out-Null }
        $raw = $c.RawData; $thumb = $c.Thumbprint
        Remove-Item "Cert:\CurrentUser\My\$thumb" -ErrorAction SilentlyContinue
    } else {
        # PowerShell 7: .NET puro, sem mexer no repositorio de certificados
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $req = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new("CN=$Name", $rsa,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $c = $req.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]$notAfter)
        if ($NoPassword) { [IO.File]::WriteAllBytes($pfxFile, $c.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pfx)) }   # sem senha
        else { [IO.File]::WriteAllBytes($pfxFile, $c.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pfx, $Password)) }
        $raw = $c.RawData; $thumb = $c.Thumbprint
    }

    # parte publica (PEM) -> app registration; --append mantem o segredo e os certificados existentes
    $pem = Join-Path ([IO.Path]::GetTempPath()) "planner-$thumb.pem"
    "-----BEGIN CERTIFICATE-----`n$([Convert]::ToBase64String($raw, 'InsertLineBreaks'))`n-----END CERTIFICATE-----" | Set-Content -Path $pem -Encoding ascii
    try { Invoke-Az ad app credential reset --id $AppId --cert "@$pem" --append -o none | Out-Null }
    finally { Remove-Item $pem -ErrorAction SilentlyContinue }
    Write-Host "  [ok] Certificado $thumb enviado para o app (expira em $($notAfter.ToString('yyyy-MM-dd')))." -ForegroundColor Green

    Write-Host "Concedendo Exchange.ManageAsApp (Office 365 Exchange Online)..."
    Grant-AppPermissions $AppId $SpId $ExchangeApp @("Exchange.ManageAsApp") "Office 365 Exchange Online"

    Write-Host "Atribuindo o papel 'Global Reader' (somente leitura) no Entra ID..."
    $raw = & az rest --method GET --uri "$GraphUri/roleManagement/directory/roleAssignments?`$filter=principalId%20eq%20'$SpId'%20and%20roleDefinitionId%20eq%20'$GlobalReader'" `
        --query "length(value)" -o tsv 2>$null
    # o az.cmd pode ecoar a linha de comando na saida: considera so a linha que e um numero
    $existing = 0
    foreach ($line in @($raw)) { if ("$line".Trim() -match '^\d+$') { $existing = [int]"$line".Trim() } }
    $script:GlobalReaderStatus = "Nao atribuido"
    if ($existing -gt 0) { Write-Host "  [ok] Global Reader (ja atribuido)"; $script:GlobalReaderStatus = "Atribuido (ja existia)" }
    else {
        $tmp = New-TemporaryFile
        try {
            @{ principalId = $SpId; roleDefinitionId = $GlobalReader; directoryScopeId = "/" } | ConvertTo-Json -Compress | Set-Content -Path $tmp -Encoding ascii
            $o = & az rest --method POST --uri "$GraphUri/roleManagement/directory/roleAssignments" --headers "Content-Type=application/json" --body "@$tmp" -o none 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Host "  [ok] Global Reader" -ForegroundColor Green; $script:GlobalReaderStatus = "Atribuido" }
            else {
                Write-Warning "Global Reader nao atribuido (precisa de Global Administrator ou Privileged Role Administrator): $($o -join ' ')"
                Write-Warning "Faca pelo portal: Entra ID > Roles and administrators > Global Reader > Add assignments > $Name"
            }
        } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
    }

    Write-Host ""
    Write-Host "Certificado para enviar ao consultor (aba Azure do cliente no planner > Certificado):" -ForegroundColor Cyan
    Write-Host "  Arquivo .pfx : $pfxFile"
    Write-Host "  Senha do .pfx: $(if ($NoPassword) { '(sem senha)' } else { $Password })"
    Write-Host "  Thumbprint   : $thumb"
    Write-Host "  Validade     : $($notAfter.ToString('yyyy-MM-dd'))"
    if ($NoPassword) { Write-Host "O .pfx esta SEM senha: quem tiver o arquivo tem a chave. Envie por canal seguro e apague o .pfx depois." -ForegroundColor Yellow }
    else { Write-Host "Envie o arquivo e a senha por canais DIFERENTES (ex.: arquivo por e-mail/SharePoint, senha por telefone/Teams) e apague o .pfx depois." -ForegroundColor Yellow }
    return [pscustomobject]@{ Path = $pfxFile; Password = $Password; NoPassword = $NoPassword; Thumbprint = $thumb; Expires = $notAfter.ToString('yyyy-MM-dd') }
}

# Gera a pagina HTML com todas as informacoes do service principal criado.
function New-ServicePrincipalReport($Info) {
    $h = { param($v) [System.Net.WebUtility]::HtmlEncode("$v") }
    $rows = { param($pairs) ($pairs | ForEach-Object { "<tr><th>$(& $h $_[0])</th><td>$($_[1])</td></tr>" }) -join "`n" }
    $sec = { param($v) "<button type='button' class='secret' title='Clique para revelar ou ocultar' aria-label='Revelar valor sensivel' onclick=""this.classList.toggle('show')"">$(& $h $v)</button>" }

    $ident = & $rows @(
        @("Nome do app", (& $h $Info.Name)),
        @("Modelo", (& $h $Info.Model)),
        @("Tenant ID", "<code>$(& $h $Info.TenantId)</code>"),
        @("Client ID (Application ID)", "<code>$(& $h $Info.AppId)</code>"),
        @("Object ID do service principal", "<code>$(& $h $Info.SpId)</code>"),
        @("Client secret", (& $sec $Info.Secret)),
        @("Segredo expira em", (& $h $Info.SecretExpires)),
        @("Criado em", (& $h $Info.CreatedAt)),
        @("Criado por", (& $h $Info.CreatedBy))
    )

    $roleRows = ""
    foreach ($s in $Info.Scopes) { foreach ($r in $Info.Roles) { $roleRows += "<tr><td>$(& $h $r)</td><td><code>$(& $h $s)</code></td><td>Somente leitura</td></tr>`n" } }

    $permRows = ""
    foreach ($p in $Info.Perms) {
        $cls = if ($p.Status -like "Concedida*") { "ok" } else { "bad" }
        $icon = if ($p.Status -like "Concedida*") { "Concedida" } else { "Atencao" }
        $permRows += "<tr><td><code>$(& $h $p.Name)</code></td><td>$(& $h $p.Api)</td><td><span class='status $cls'><span aria-hidden='true'>$(if ($cls -eq 'ok') { '&#10003;' } else { '!' })</span> $(& $h $p.Status)</span></td></tr>`n"
    }
    if (-not $permRows) { $permRows = "<tr><td colspan='3'>Este modelo nao usa permissoes de aplicativo do Graph.</td></tr>" }
    $granted = @($Info.Perms | Where-Object { $_.Status -like "Concedida*" }).Count

    $certBlock = "<div class='empty-state'><span>Sem certificado</span><p>Este modelo nao solicita a geracao de um arquivo PFX.</p></div>"
    if ($Info.Cert) {
        $certBlock = "<div class='table-wrap'><table>" + (& $rows @(
            @("Arquivo .pfx", "<code>$(& $h $Info.Cert.Path)</code>"),
            @("Senha do .pfx", $(if ($Info.Cert.NoPassword) { "(sem senha)" } else { & $sec $Info.Cert.Password })),
            @("Thumbprint", "<code>$(& $h $Info.Cert.Thumbprint)</code>"),
            @("Validade", (& $h $Info.Cert.Expires)),
            @("Global Reader (Entra ID)", (& $h $Info.GlobalReader))
        )) + "</table></div><div class='callout warning'><div class='callout-icon'>!</div><div><strong>Proteja o certificado</strong><p>$(if ($Info.Cert.NoPassword) { 'O .pfx esta SEM senha: quem tiver o arquivo tem a chave. Envie por canal seguro e apague o .pfx do computador depois.' } else { 'Envie o .pfx e a senha por canais DIFERENTES e apague o .pfx do computador depois.' })</p></div></div>"
    }

    $envHtml = & $h $Info.EnvText
    $html = @"
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Service principal - $(& $h $Info.Name)</title>
<style>
:root{--bg:#f4f7fb;--paper:#fff;--ink:#14213d;--muted:#5d6b82;--blue:#2563eb;--blue-dark:#1746b0;--cyan:#0891b2;--green:#16a34a;--amber:#d97706;--red:#dc2626;--purple:#7c3aed;--line:#dbe3ef;--code:#0f172a;--code-ink:#e2e8f0;--shadow:0 14px 40px rgba(15,23,42,.1);--radius:18px}
@media(prefers-color-scheme:dark){:root{--bg:#08101d;--paper:#101a2b;--ink:#edf4ff;--muted:#a9b7cc;--blue:#60a5fa;--blue-dark:#3b82f6;--cyan:#22d3ee;--green:#4ade80;--amber:#fbbf24;--red:#fb7185;--purple:#c084fc;--line:#293751;--code:#060b14;--code-ink:#dbeafe;--shadow:0 14px 40px rgba(0,0,0,.32)}}
*{box-sizing:border-box}html{scroll-behavior:smooth}body{margin:0;color:var(--ink);background:radial-gradient(circle at 10% 0%,rgba(37,99,235,.12),transparent 32rem),radial-gradient(circle at 100% 18rem,rgba(8,145,178,.1),transparent 28rem),var(--bg);font:16px/1.65 "Segoe UI",system-ui,-apple-system,sans-serif}
.shell{width:min(1120px,calc(100% - 32px));margin:0 auto}.hero{position:relative;overflow:hidden;margin:24px auto 0;padding:50px 54px;border-radius:28px;color:#fff;background:linear-gradient(125deg,#102a68 0%,#174fc6 55%,#078aa7 100%);box-shadow:var(--shadow)}
.hero:after{content:"";position:absolute;right:-90px;top:-110px;width:360px;height:360px;border:72px solid rgba(255,255,255,.09);border-radius:50%}.eyebrow{display:inline-flex;margin-bottom:16px;padding:7px 12px;border:1px solid rgba(255,255,255,.28);border-radius:999px;background:rgba(255,255,255,.12);font-size:.78rem;font-weight:800;letter-spacing:.08em;text-transform:uppercase}
.hero h1{position:relative;z-index:1;max-width:800px;margin:0;font-size:clamp(2.3rem,6vw,4rem);line-height:1.04;letter-spacing:-.045em}.hero p{position:relative;z-index:1;max-width:800px;margin:18px 0 0;color:rgba(255,255,255,.9);font-size:1.08rem}.hero-meta{position:relative;z-index:1;display:flex;flex-wrap:wrap;gap:10px;margin-top:24px}.pill{padding:7px 11px;border-radius:999px;background:rgba(4,23,64,.3);font-size:.88rem}
main{padding:32px 0 80px}nav{display:flex;flex-wrap:wrap;gap:10px;margin-bottom:28px}nav a{padding:8px 12px;border:1px solid var(--line);border-radius:999px;color:var(--ink);background:var(--paper);font-size:.86rem;font-weight:700;text-decoration:none}nav a:hover{border-color:var(--blue);color:var(--blue)}
section{scroll-margin-top:20px;margin:26px 0;padding:32px;border:1px solid var(--line);border-radius:var(--radius);background:var(--paper);box-shadow:var(--shadow)}.section-title{display:flex;gap:16px;align-items:flex-start;margin-bottom:18px}.section-number{display:grid;flex:0 0 48px;height:48px;place-items:center;border-radius:14px;color:#fff;background:linear-gradient(145deg,var(--blue),var(--cyan));font-weight:900;box-shadow:0 8px 18px rgba(37,99,235,.24)}
h2{margin:0;font-size:clamp(1.5rem,3vw,2.05rem);line-height:1.18;letter-spacing:-.025em}.lead{margin:.35em 0;color:var(--muted);font-size:1.02rem}p{margin:.65em 0 1em}strong{color:inherit}
code{padding:.16rem .42rem;border:1px solid var(--line);border-radius:6px;background:rgba(148,163,184,.11);font:500 .88em Consolas,"Cascadia Code",monospace;overflow-wrap:anywhere}pre{overflow:auto;margin:14px 0;padding:18px 20px;border:1px solid #24334f;border-radius:12px;color:var(--code-ink);background:var(--code)}pre code{padding:0;border:0;color:inherit;background:transparent}
.cards{display:grid;grid-template-columns:repeat(3,1fr);gap:16px;margin:20px 0}.card{padding:19px;border:1px solid var(--line);border-top:4px solid var(--blue);border-radius:14px;background:linear-gradient(180deg,rgba(37,99,235,.04),transparent)}.card.green{border-top-color:var(--green)}.card.purple{border-top-color:var(--purple)}.card-icon{display:grid;width:42px;height:42px;margin-bottom:12px;place-items:center;border-radius:12px;color:#fff;background:var(--blue);font-weight:900}.card.green .card-icon{background:var(--green)}.card.purple .card-icon{background:var(--purple)}.card p{margin:7px 0 0;color:var(--muted);font-size:.93rem}.card h3{margin:0;font-size:1rem}
.callout{display:grid;grid-template-columns:42px 1fr;gap:14px;margin:18px 0;padding:16px 18px;border:1px solid rgba(37,99,235,.28);border-radius:13px;background:rgba(37,99,235,.07)}.callout.warning{border-color:rgba(217,119,6,.35);background:rgba(217,119,6,.08)}.callout.danger{border-color:rgba(220,38,38,.32);background:rgba(220,38,38,.07)}.callout-icon{display:grid;width:40px;height:40px;place-items:center;border-radius:11px;color:#fff;background:var(--blue);font-weight:900}.warning .callout-icon{background:var(--amber)}.danger .callout-icon{background:var(--red)}.callout p{margin:2px 0 0;color:var(--muted)}
.table-wrap{overflow-x:auto;margin:16px 0;border:1px solid var(--line);border-radius:13px}table{width:100%;border-collapse:collapse;min-width:620px}th,td{padding:11px 13px;border-bottom:1px solid var(--line);vertical-align:top;text-align:left}th{width:29%;background:rgba(148,163,184,.09)}table.list th{width:auto;color:#fff;background:linear-gradient(90deg,var(--blue-dark),var(--blue));font-size:.87rem}tr:last-child th,tr:last-child td{border-bottom:0}
.status{display:inline-flex;align-items:center;gap:6px;padding:4px 8px;border-radius:999px;font-size:.8rem;font-weight:800}.status.ok{color:#06722e;background:rgba(22,163,74,.12)}.status.bad{color:#b91c1c;background:rgba(220,38,38,.1)}
.secret{max-width:100%;padding:5px 8px;border:1px solid var(--line);border-radius:7px;color:var(--ink);background:rgba(148,163,184,.11);font:500 .9rem Consolas,monospace;filter:blur(6px);cursor:pointer;transition:filter .15s ease;text-align:left}.secret:focus,.secret.show{filter:none}
.empty-state{padding:26px;border:1px dashed var(--line);border-radius:13px;text-align:center;background:rgba(148,163,184,.05)}.empty-state span{display:inline-block;padding:5px 10px;border-radius:999px;color:var(--muted);background:rgba(148,163,184,.12);font-weight:800}.empty-state p{margin-bottom:0;color:var(--muted)}
svg.flow{display:block;width:100%;height:auto;margin:20px 0;border:1px solid var(--line);border-radius:15px;background:linear-gradient(135deg,rgba(37,99,235,.05),rgba(8,145,178,.04))}
@media(max-width:760px){.shell{width:min(100% - 20px,1120px)}.hero{padding:36px 24px;border-radius:20px}section{padding:24px 18px}.cards{grid-template-columns:1fr}}
@media print{body{color:#111827;background:#fff;font-size:11pt}.shell{width:100%}.hero{margin:0;border-radius:0;box-shadow:none}main{padding-top:18px}nav{display:none}section{break-inside:avoid;margin:16px 0;padding:20px;box-shadow:none}.secret{filter:none}.callout{break-inside:avoid}}
</style>
</head>
<body>
<header class="hero shell">
  <div class="eyebrow">Relatorio de instalacao</div>
  <h1>Service Principal<br>$(& $h $Info.Name)</h1>
  <p>Identidade criada para o CloudShift Blueprint com o modelo <strong>$(& $h $Info.Model)</strong>.</p>
  <div class="hero-meta">
    <span class="pill">Acesso somente leitura</span>
    <span class="pill">Gerado em $(& $h $Info.CreatedAt)</span>
    <span class="pill">Por $(& $h $Info.CreatedBy)</span>
  </div>
</header>
<main class="shell">
  <nav aria-label="Conteudo do relatorio">
    <a href="#identificacao">Identificacao</a>
    <a href="#acesso">Acesso</a>
    <a href="#permissoes">Permissoes</a>
    <a href="#certificado">Certificado</a>
    <a href="#dados">Dados gerados</a>
  </nav>
  <div class="callout danger">
    <div class="callout-icon">!</div>
    <div><strong>Documento sensivel</strong><p>Este arquivo pode conter o Client Secret e a senha do PFX. Os valores borrados sao revelados ao clicar. Guarde em local seguro e nao envie para controle de versao.</p></div>
  </div>
  <section id="identificacao">
    <div class="section-title"><span class="section-number">01</span><div><h2>Identificacao</h2><p class="lead">Dados principais da identidade criada no tenant.</p></div></div>
    <div class="table-wrap"><table>$ident</table></div>
  </section>
  <section id="acesso">
    <div class="section-title"><span class="section-number">02</span><div><h2>Escopo de acesso</h2><p class="lead">Roles e escopos atribuídos ao service principal.</p></div></div>
    <div class="cards">
      <article class="card"><div class="card-icon">ID</div><h3>Entra ID</h3><p>Emite o token usado pelo aplicativo.</p></article>
      <article class="card green"><div class="card-icon">R</div><h3>Azure</h3><p>Consulta recursos com as roles listadas abaixo.</p></article>
      <article class="card purple"><div class="card-icon">G</div><h3>Microsoft Graph</h3><p>Le informacoes de identidades, seguranca e configuracao.</p></article>
    </div>
    <svg class="flow" viewBox="0 0 920 210" role="img" aria-label="Fluxo de acesso somente leitura">
      <defs><marker id="reportArrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="#64748b"/></marker></defs>
      <path d="M235 105H355M585 75H715M585 135H715" fill="none" stroke="#64748b" stroke-width="3" marker-end="url(#reportArrow)"/>
      <rect x="35" y="52" width="200" height="106" rx="20" fill="#ede9fe" stroke="#7c3aed" stroke-width="2"/><text x="135" y="94" text-anchor="middle" font-size="17" font-weight="700" fill="#14213d">Service principal</text><text x="135" y="120" text-anchor="middle" font-size="13" fill="#53627a">credencial do aplicativo</text>
      <rect x="355" y="52" width="230" height="106" rx="20" fill="#dcfce7" stroke="#16a34a" stroke-width="2"/><text x="470" y="94" text-anchor="middle" font-size="17" font-weight="700" fill="#14213d">Microsoft Entra ID</text><text x="470" y="120" text-anchor="middle" font-size="13" fill="#53627a">autentica e emite token</text>
      <rect x="715" y="30" width="170" height="66" rx="17" fill="#e0f2fe" stroke="#0891b2" stroke-width="2"/><text x="800" y="70" text-anchor="middle" font-size="15" font-weight="700" fill="#14213d">Azure ARM</text>
      <rect x="715" y="114" width="170" height="66" rx="17" fill="#fef3c7" stroke="#d97706" stroke-width="2"/><text x="800" y="154" text-anchor="middle" font-size="15" font-weight="700" fill="#14213d">Microsoft Graph</text>
    </svg>
    <div class="table-wrap"><table class="list"><thead><tr><th>Role</th><th>Escopo</th><th>Acesso</th></tr></thead><tbody>$roleRows</tbody></table></div>
  </section>
  <section id="permissoes">
    <div class="section-title"><span class="section-number">03</span><div><h2>Permissoes de aplicativo</h2><p class="lead">$granted de $($Info.Perms.Count) permissoes registradas como concedidas.</p></div></div>
    <p>Confira em <strong>App registrations &rsaquo; $(& $h $Info.Name) &rsaquo; API permissions</strong>.</p>
    <div class="table-wrap"><table class="list"><thead><tr><th>Permissao</th><th>API</th><th>Status</th></tr></thead><tbody>$permRows</tbody></table></div>
  </section>
  <section id="certificado">
    <div class="section-title"><span class="section-number">04</span><div><h2>Certificado PFX</h2><p class="lead">Autenticacao do aplicativo com certificado, quando habilitada.</p></div></div>
    $certBlock
  </section>
  <section id="dados">
    <div class="section-title"><span class="section-number">05</span><div><h2>Dados gerados</h2><p class="lead">Copie estes valores para um cofre ou sistema de configuracao aprovado.</p></div></div>
    <pre><code>$envHtml</code></pre>
    <div class="callout danger"><div class="callout-icon">!</div><div><strong>Copie e proteja imediatamente</strong><p>O Client Secret nao pode ser recuperado depois. Se o arquivo for armazenado por engano em local inseguro, revogue a credencial e gere uma nova.</p></div></div>
  </section>
</main>
</body>
</html>
"@
    $file = Join-Path (Get-Location) "service-principal-$($Info.Name).html"
    Set-Content -Path $file -Value $html -Encoding utf8
    return $file
}

# Pergunta como proteger o .pfx: senha aleatoria, senha escolhida ou sem senha. Devolve @{ Password; None }.
function Read-PfxPasswordChoice {
    Write-Host ""
    Write-Host "Senha do .pfx:" -ForegroundColor Cyan
    Write-Host "  1) Gerar uma senha aleatoria"
    Write-Host "  2) Definir a minha senha"
    Write-Host "  3) Sem senha"
    while ($true) {
        switch (Read-Host "Escolha [1-3]") {
            "1" { return @{ Password = ""; None = $false } }
            "2" {
                while ($true) {
                    $s1 = Read-Host "Digite a senha do .pfx" -AsSecureString
                    $s2 = Read-Host "Repita a senha" -AsSecureString
                    $p1 = [System.Net.NetworkCredential]::new("", $s1).Password
                    $p2 = [System.Net.NetworkCredential]::new("", $s2).Password
                    if (-not $p1) { Write-Warning "A senha nao pode ser vazia (use a opcao 3 para criar sem senha)."; continue }
                    if ($p1 -ne $p2) { Write-Warning "As senhas nao conferem."; continue }
                    return @{ Password = $p1; None = $false }
                }
            }
            "3" { return @{ Password = ""; None = $true } }
            default { Write-Warning "Opcao invalida." }
        }
    }
}

# Localiza o app pelo nome (ou AppId), com fallback para o nome antigo.
function Find-PlannerApp([string] $Name, [string] $AppId) {
    if (-not $AppId) { $AppId = Invoke-Az ad app list --display-name $Name --query "[0].appId" -o tsv }
    if (-not $AppId -and $Name -eq "sp-cloudshift-blueprint-reader") {
        $AppId = Invoke-Az ad app list --display-name $LegacyName --query "[0].appId" -o tsv
        if ($AppId) { $Name = $LegacyName; Write-Host "Usando o app existente '$Name' (nome anterior)." }
    }
    return @{ AppId = $AppId; Name = $Name }
}

# ---------------------------------------------------------------- opcao 1: criar service principal
function Start-CreateServicePrincipal {
    Write-Host ""
    Write-Host "Modelo do cliente:" -ForegroundColor Cyan
    Write-Host "  1) Completo            (Reader + Cost Management Reader + Graph + certificado)"
    Write-Host "  2) Somente FinOps      (somente Cost Management Reader)"
    Write-Host "  3) Avaliacao on-premises (Reader)"
    Write-Host "  4) Seguranca           (Reader + Graph + certificado)"
    $m = Read-Host "Escolha [1-4]"
    $costReader = $false; $costOnly = $false; $graph = $false; $cert = $false
    switch ($m) {
        "1" { $costReader = $true; $graph = $true; $cert = $true }
        "2" { $costOnly = $true }
        "3" { }
        "4" { $graph = $true; $cert = $true }
        default { Write-Warning "Opcao invalida."; return }
    }

    $script:PermLog = New-Object System.Collections.ArrayList
    $script:GlobalReaderStatus = ""
    $certInfo = $null
    $modelName = switch ($m) { "1" { "Completo" } "2" { "Somente FinOps" } "3" { "Avaliacao on-premises" } "4" { "Seguranca" } }
    $name = Read-Default "Nome do app" $DisplayName
    $secretMonths = [int](Read-Default "Validade do segredo em meses" "12")
    $newSecret = (Read-Host "Gerar um novo segredo? (S/n)") -notmatch '^[nN]'

    $account = Invoke-Az account show -o json | ConvertFrom-Json
    $tenantId = $account.tenantId
    Write-Host "Tenant: $tenantId (conta: $($account.user.name))" -ForegroundColor Cyan

    $scopes = @(); $subsLine = ""; $mgLine = ""
    $mg = Read-Host "Management group (Enter para usar assinaturas)"
    if ($mg) {
        $scopes += "/providers/Microsoft.Management/managementGroups/$mg"; $mgLine = $mg
    } else {
        $subs = Read-Host "Assinaturas separadas por virgula (Enter = atual: $($account.name))"
        $ids = if ($subs) { @($subs -split '[,; ]+' | Where-Object { $_ }) } else { @($account.id) }
        $scopes += $ids | ForEach-Object { "/subscriptions/$_" }
        $subsLine = $ids -join ","
    }

    # app + SP
    $found = Find-PlannerApp $name $null
    $appId = $found.AppId; $name = $found.Name
    if (-not $appId) {
        Write-Host "Criando App Registration '$name'..."
        $appId = Invoke-Az ad app create --display-name $name --sign-in-audience AzureADMyOrg --query appId -o tsv
    } else {
        Write-Host "App Registration ja existe ($appId) - reutilizando." -ForegroundColor Yellow
    }
    $spId = Invoke-Az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
    if (-not $spId) {
        Write-Host "Criando service principal..."
        $spId = Invoke-Az ad sp create --id $appId --query id -o tsv
        Start-Sleep -Seconds 15   # replicacao do Entra ID antes da atribuicao de roles
    }

    # segredo
    $secret = "(mantido o segredo atual)"
    if ($newSecret) {
        $end = (Get-Date).AddMonths($secretMonths).ToString("yyyy-MM-dd")
        Write-Host "Gerando client secret (expira em $end)..."
        $out = Invoke-Az ad app credential reset --id $appId --append --display-name "migration-planner" --end-date $end --query password -o tsv
        # o az.cmd pode ecoar a linha de comando na saida: o segredo e a ultima linha nao vazia
        $secret = @($out | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) | Select-Object -Last 1
        if (-not $secret) { Write-Warning "O Azure CLI nao devolveu o segredo. Crie um em Certificates & secrets e use o Value."; $secret = "(nao gerado)" }
    }

    # roles (somente leitura)
    $roles = @("Reader")
    if ($costReader) { $roles += "Cost Management Reader" }
    if ($costOnly) { $roles = @("Cost Management Reader") }
    foreach ($scope in $scopes) {
        foreach ($role in $roles) {
            Write-Host "Atribuindo '$role' em $scope"
            for ($i = 0; $i -lt 5; $i++) {
                & az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
                    --role $role --scope $scope -o none 2>$null
                if ($LASTEXITCODE -eq 0) { break }
                Start-Sleep -Seconds 10
            }
            if ($LASTEXITCODE -ne 0) { Write-Warning "Nao foi possivel atribuir '$role' em $scope (verifique suas permissoes)." }
        }
    }

    # Microsoft Graph + consentimento
    if ($graph) {
        Write-Host "Concedendo $($GraphPerms.Count) permissoes de aplicativo do Microsoft Graph..."
        Grant-AppPermissions $appId $spId $GraphApp $GraphPerms "Microsoft Graph"
    }

    # certificado
    $certDone = $false
    if ($cert) {
        $path = Read-Default "Onde gravar o .pfx" (Join-Path (Get-Location) "$name.pfx")
        $months = [int](Read-Default "Validade do certificado em meses" "12")
        $pwc = Read-PfxPasswordChoice
        $certInfo = New-PlannerCertificate $appId $spId $name $path $pwc.Password $months $pwc.None
        $certDone = $true
    }

    $envText = @"
AZURE_TENANT_ID=$tenantId
AZURE_CLIENT_ID=$appId
AZURE_CLIENT_SECRET=$secret
AZURE_SUBSCRIPTION_IDS=$subsLine
AZURE_MANAGEMENT_GROUP=$mgLine
TARGET_REGION=$TargetRegion
COLLECT_COSTS=$(if ($costReader -or $costOnly) { 'true' } else { 'false' })
SYNC_INTERVAL_MINUTES=0
"@
    Write-Host ""
    Write-Host "Service principal pronto: appId=$appId objectId=$spId" -ForegroundColor Green
    Write-Host "Roles: $($roles -join ', ') (somente leitura)" -ForegroundColor Green
    if ($graph -or $certDone) { Write-Host "Confira em App registrations > $name > API permissions (status 'Granted')." -ForegroundColor Green }
    Write-Host "`nDados para cadastrar no planner (guarde o segredo com seguranca, ele nao sera exibido novamente):`n" -ForegroundColor Cyan
    Write-Host $envText
    Write-Host ""
    Write-Host "================ RESUMO (copie agora) ================" -ForegroundColor Yellow
    Write-Host "  Tenant ID    : $tenantId"
    Write-Host "  Client ID    : $appId"
    Write-Host "  Client secret: $secret" -ForegroundColor Green
    if ($certInfo) {
        Write-Host "  Arquivo .pfx : $($certInfo.Path)"
        Write-Host "  Senha do .pfx: $(if ($certInfo.NoPassword) { '(sem senha)' } else { $certInfo.Password })" -ForegroundColor Green
        Write-Host "  Thumbprint   : $($certInfo.Thumbprint)"
    }
    Write-Host "======================================================" -ForegroundColor Yellow

    # pagina HTML com todas as informacoes do service principal
    $info = [pscustomobject]@{
        Name = $name; Model = $modelName; TenantId = $tenantId; AppId = $appId; SpId = $spId
        Secret = $secret; SecretExpires = $(if ($newSecret) { (Get-Date).AddMonths($secretMonths).ToString("yyyy-MM-dd") } else { "(segredo anterior mantido)" })
        CreatedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm"); CreatedBy = $account.user.name
        Scopes = $scopes; Roles = $roles; Perms = @($script:PermLog); Cert = $certInfo
        GlobalReader = $script:GlobalReaderStatus; EnvText = $envText
    }
    try {
        $report = New-ServicePrincipalReport $info
        Write-Host ""
        Write-Host "Pagina HTML gerada: $report" -ForegroundColor Cyan
        Write-Host "Ela contem o segredo e a senha do .pfx: guarde em local seguro." -ForegroundColor Yellow
        try { Start-Process $report } catch { }
    } catch { Write-Warning "Nao foi possivel gerar a pagina HTML: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- opcao 2: gerar certificado
function Start-CreateCertificate {
    Write-Host ""
    $account = Invoke-Az account show -o json | ConvertFrom-Json
    Write-Host "Tenant: $($account.tenantId) (conta: $($account.user.name))" -ForegroundColor Cyan

    $name = Read-Default "Nome do app" $DisplayName
    $appIdIn = Read-Host "Client ID do app (Enter para procurar pelo nome)"
    $found = Find-PlannerApp $name $appIdIn
    $appId = $found.AppId; $name = $found.Name
    if (-not $appId) { throw "App '$name' nao encontrado. Informe o Client ID ou crie o service principal (opcao 1)." }
    $spId = Invoke-Az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
    if (-not $spId) { throw "O app $appId nao tem service principal neste tenant." }
    Write-Host "App: $appId  -  service principal: $spId"

    $path = Read-Default "Onde gravar o .pfx" (Join-Path (Get-Location) "planner.pfx")
    $months = [int](Read-Default "Validade do certificado em meses" "12")
    $script:PermLog = New-Object System.Collections.ArrayList
    $pwc = Read-PfxPasswordChoice
    $null = New-PlannerCertificate $appId $spId $name $path $pwc.Password $months $pwc.None
}

# ---------------------------------------------------------------- menu
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw "Azure CLI (az) nao encontrado. Instale em https://aka.ms/azcli" }

while ($true) {
    Write-Host ""
    Write-Host "=== CloudShift Blueprint - Service principal ===" -ForegroundColor Cyan
    Write-Host "  1) Criar service principal"
    Write-Host "  2) Gerar certificado (.pfx) para um service principal existente"
    Write-Host "  0) Sair"
    $op = Read-Host "Escolha"
    try {
        switch ($op) {
            "1" { Start-CreateServicePrincipal }
            "2" { Start-CreateCertificate }
            "0" { return }
            default { Write-Warning "Opcao invalida." }
        }
    } catch {
        Write-Host "Erro: $($_.Exception.Message)" -ForegroundColor Red
    }
}
