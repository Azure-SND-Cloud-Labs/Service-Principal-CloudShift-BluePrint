# Instalação pelo menu interativo

## 1. Confira os pré-requisitos

| Componente | Requisito |
|---|---|
| 🧰 PowerShell | Windows PowerShell 5.1 ou PowerShell 7 |
| ☁️ Azure CLI | Comando `az` disponível |
| 🌐 Rede | HTTPS para Azure, Entra ID e Microsoft Graph |
| 📁 Arquivos | Permissão para salvar o PFX |

```powershell
az version
$PSVersionTable.PSVersion
az --version
```

## 2. Confirme as permissões administrativas

| Etapa | Função necessária |
|---|---|
| Registrar o aplicativo | Permissão para registrar apps no tenant |
| Criar atribuições Azure | `Owner` ou `User Access Administrator` |
| Consentir Graph e Exchange | `Global Administrator` ou `Privileged Role Administrator` |

> [!WARNING]
> Se a conta não possuir todas as funções, o script pode criar o app, mas falhar ao conceder consentimentos ou roles.

## 3. Entre no tenant correto

```powershell
az login --tenant <tenant-id>
az account show
az account list --output table
az account set --subscription <subscription-id>
```

Confira cuidadosamente o tenant e a assinatura antes de continuar.

## 4. Abra a pasta do script

```powershell
Set-Location "$HOME\Downloads"
Get-Item .\Manage-PlannerServicePrincipal.ps1
```

Use a pasta real onde o arquivo foi salvo.

## 5. Execute o menu

```powershell
Unblock-File .\Manage-PlannerServicePrincipal.ps1
.\Manage-PlannerServicePrincipal.ps1
```

O Windows pode exigir `Unblock-File` para um arquivo recém-baixado.

## 6. Crie a identidade

1. Digite `1`.
2. Escolha o modelo do cliente.
3. Informe o nome do app ou aceite o padrão.
4. Defina a validade do segredo.
5. Responda se deseja gerar um novo segredo.
6. Informe um management group ou as assinaturas.
7. Nos modelos com certificado, informe o caminho e a validade.

> [!IMPORTANT]
> Pressionar Enter aceita o valor exibido entre colchetes.

## 7. Preserve o resultado

O Client Secret não pode ser recuperado. Ao concluir:

- copie o Tenant ID;
- copie o Client ID;
- armazene imediatamente o Client Secret no cofre;
- guarde o PFX e a senha em canais seguros e separados;
- remova a cópia local do PFX quando já estiver protegida.

[Voltar ao início](Home)
