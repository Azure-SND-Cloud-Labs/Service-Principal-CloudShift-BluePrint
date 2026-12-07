# Service Principal — CloudShift Blueprint

<div align="center">

![Fluxo do service principal](https://raw.githubusercontent.com/Azure-SND-Cloud-Labs/Service-Principal-CloudShift-BluePrint/main/assets/service-principal-flow.svg)

## Manual completo para criar a identidade de leitura no Azure

**PowerShell + Azure CLI + Microsoft Entra ID**

</div>

> [!IMPORTANT]
> O processo pode criar um Client Secret e um certificado PFX. Nunca publique esses valores.

## Objetivo

O script `Manage-PlannerServicePrincipal.ps1` cria e configura uma identidade somente leitura no Microsoft Entra ID. Ela permite que o CloudShift Blueprint consulte recursos do Azure e APIs da Microsoft sem reutilizar a conta pessoal de um administrador.

## O menu do script

```text
=== CloudShift Blueprint - Service principal ===
  1) Criar service principal
  2) Gerar certificado (.pfx) para um service principal existente
  0) Sair
```

| Opção | Finalidade |
|:---:|---|
| 🟦 **1** | Criar ou reutilizar o App Registration e configurar o acesso. |
| 🟪 **2** | Gerar ou renovar o certificado de um app existente. |
| 🔴 **0** | Encerrar o script. |

## Mapa da wiki

1. [Instalação](Instalacao)
2. [Modelos e permissões](Modelos-e-Permissoes)
3. [Certificados](Certificados)
4. [Segurança e solução de problemas](Seguranca-e-Solucao-de-Problemas)

## Download verificado

Baixe o script, o manual e o checksum pela
[página Releases](https://github.com/Azure-SND-Cloud-Labs/Service-Principal-CloudShift-BluePrint/releases).

Confirme a integridade antes da execução:

```powershell
$expected = ((Get-Content .\Manage-PlannerServicePrincipal.ps1.sha256 -Raw).Trim() -split '\s+')[0]
$actual = (Get-FileHash .\Manage-PlannerServicePrincipal.ps1 -Algorithm SHA256).Hash
if ($expected -ne $actual) { throw "O script foi alterado." }
```

## Princípio visual do fluxo

```mermaid
flowchart LR
    Admin["👤 Administrador"] --> PS["🧰 Script PowerShell"]
    PS --> Entra["🔐 Microsoft Entra ID"]
    Entra --> Azure["☁️ Azure"]
    Entra --> Graph["🧭 Microsoft Graph"]
    Entra --> Exchange["📨 Exchange Online"]
```

> [!TIP]
> Para a primeira instalação, use a opção **1** e escolha o menor modelo que atende aos módulos necessários.
