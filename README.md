# CloudShift Blueprint — Service Principal

<div align="center">

# Service Principal para Microsoft Azure

**Automatize a criação de uma identidade somente leitura para o CloudShift Blueprint**

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE?logo=powershell&logoColor=white)](#pré-requisitos)
[![Azure CLI](https://img.shields.io/badge/Azure%20CLI-obrigatório-0078D4?logo=microsoftazure&logoColor=white)](#pré-requisitos)
[![Acesso](https://img.shields.io/badge/Acesso-somente%20leitura-2EA043)](#princípio-de-menor-privilégio)

</div>

> [!IMPORTANT]
> O script pode gerar e exibir um Client Secret e a senha de um certificado PFX. Guarde esses valores em um cofre aprovado. Nunca faça commit deles.

## Visão geral

Este repositório disponibiliza:

- [`Manage-PlannerServicePrincipal.ps1`](Manage-PlannerServicePrincipal.ps1): menu PowerShell interativo para criar o App Registration, o service principal, as roles do Azure, permissões do Microsoft Graph e certificados;
- [`Manage-PlannerServicePrincipal.ps1.sha256`](Manage-PlannerServicePrincipal.ps1.sha256): checksum SHA-256 oficial do script;
- [`service-principal.html`](service-principal.html): manual visual completo, responsivo e pronto para impressão;
- [`wiki/`](wiki): versão do manual organizada como wiki do GitHub;
- [`assets/service-principal-flow.svg`](assets/service-principal-flow.svg): diagrama reutilizável do fluxo de acesso.

<p align="center">
  <img src="assets/service-principal-flow.svg" alt="Fluxo de criação do service principal" width="920">
</p>

## O que o script faz

O script oferece duas operações principais:

| Opção | Operação | Quando usar |
|:---:|---|---|
| **1** | Criar service principal | Primeira instalação ou criação de novas credenciais. |
| **2** | Gerar ou renovar certificado | O service principal já existe e precisa de um PFX. |
| **0** | Sair | Encerrar o menu sem iniciar outra operação. |

Durante a opção **1**, o usuário pode escolher entre:

| Modelo | Reader | Cost Management Reader | Microsoft Graph | Certificado |
|---|:---:|:---:|:---:|:---:|
| Completo | ✅ | ✅ | ✅ | ✅ |
| Somente FinOps | — | ✅ | — | — |
| Avaliação on-premises | ✅ | — | — | — |
| Segurança | ✅ | — | ✅ | ✅ |

## Princípio de menor privilégio

O script foi criado para conceder **somente permissões de leitura**. Não atribua `Contributor`, `Owner` ou funções de escrita ao service principal usado pelo planner.

```mermaid
flowchart LR
    A["Administrador"] --> B["Script PowerShell"]
    B --> C["Microsoft Entra ID"]
    C --> D["Azure Resource Manager"]
    C --> E["Microsoft Graph"]
    C --> F["Exchange Online"]
    D -->|Reader| G["Inventário e dependências"]
    D -->|Cost Management Reader| H["Custos"]
    E -->|Permissões de leitura| I["Identidades e segurança"]
    F -->|Certificado| J["Configurações de Exchange"]
```

## Pré-requisitos

### Ferramentas

- Windows PowerShell 5.1 ou PowerShell 7;
- Azure CLI instalado e acessível pelo comando `az`;
- conectividade HTTPS com Azure, Microsoft Entra ID e Microsoft Graph;
- permissão para criar ou escrever o arquivo PFX na pasta escolhida.

Verifique o ambiente:

```powershell
az version
$PSVersionTable.PSVersion
az --version
```

Se necessário, instale o Azure CLI pelo [guia oficial](https://aka.ms/azcli).

### Permissões administrativas

| Tarefa | Permissão necessária |
|---|---|
| Criar App Registration e service principal | Permissão para registrar aplicativos no tenant. |
| Atribuir roles do Azure | `Owner` ou `User Access Administrator` nas assinaturas ou no management group. |
| Consentir Graph, Exchange e Global Reader | `Global Administrator` ou `Privileged Role Administrator`. |

> [!WARNING]
> A conta que cria o aplicativo pode não possuir permissão para conceder consentimento administrativo ou atribuir roles. Envolva o administrador do tenant antes da execução.

## Como executar

1. Salve o script em uma pasta local.
2. Abra o PowerShell nessa pasta.
3. Entre no tenant correto.
4. Desbloqueie o arquivo, se o Windows marcou o download.
5. Execute o script.

```powershell
Set-Location "$HOME\Downloads"

az login --tenant <tenant-id>
az account show
az account list --output table
az account set --subscription <subscription-id>

Unblock-File .\Manage-PlannerServicePrincipal.ps1
.\Manage-PlannerServicePrincipal.ps1
```

Substitua `$HOME\Downloads` pela pasta onde o script foi salvo.

### Criar o service principal

1. Digite `1` no menu principal.
2. Selecione o modelo do cliente.
3. Informe ou aceite o nome do aplicativo.
4. Defina a validade do segredo.
5. Informe se deseja gerar um novo segredo.
6. Informe o management group ou as assinaturas.
7. Para modelos com certificado, informe caminho e validade.
8. Copie imediatamente os dados do resumo final.

### Gerar ou renovar o certificado

1. Digite `2` no menu principal.
2. Informe o nome do app ou pressione Enter para usar o padrão.
3. Informe o Client ID ou deixe em branco para pesquisar pelo nome.
4. Informe o caminho do PFX e a validade.
5. Armazene a senha, o thumbprint e a data de validade.

> [!NOTE]
> O script anexa o certificado com `--append`. Credenciais existentes não são removidas automaticamente.

## Verifique a integridade do script

Após o download, mantenha o script e o arquivo de checksum na mesma pasta e execute:

```powershell
$expected = ((Get-Content .\Manage-PlannerServicePrincipal.ps1.sha256 -Raw).Trim() -split '\s+')[0]
$actual = (Get-FileHash .\Manage-PlannerServicePrincipal.ps1 -Algorithm SHA256).Hash

if ($expected -eq $actual) {
    Write-Host "Integridade confirmada." -ForegroundColor Green
} else {
    throw "ATENCAO: o arquivo foi alterado ou os arquivos nao correspondem."
}
```

Também é possível usar o formato padrão:

```powershell
Get-FileHash .\Manage-PlannerServicePrincipal.ps1 -Algorithm SHA256
Get-Content .\Manage-PlannerServicePrincipal.ps1.sha256
```

Os dois hashes devem ser idênticos. Baixe os arquivos pela [página Releases](https://github.com/Azure-SND-Cloud-Labs/Service-Principal-CloudShift-BluePrint/releases).

## Relatório HTML gerado pelo script

A opção de criação também produz um relatório como:

```text
service-principal-<nome-do-app>.html
```

O relatório utiliza a mesma identidade visual do manual:

- cabeçalho CloudShift Blueprint;
- cartões com cores por categoria;
- diagrama de fluxo;
- tabela visual de roles e permissões;
- alertas de segurança;
- Client Secret e senha do PFX ocultos até o clique;
- layout responsivo, modo escuro e versão para impressão.

## Segurança das credenciais

```text
🔐 Client Secret  → não pode ser recuperado
📄 PFX            → contém a chave privada
🔑 Senha do PFX   → deve ser enviada por canal separado
🗑️ Arquivo local  → excluir após armazenamento seguro
```

- Guarde as credenciais em um cofre corporativo aprovado.
- Separe o canal de envio do PFX da senha.
- Não redirecione a saída completa para logs.
- Planeje a renovação antes do vencimento.
- Revogue e recrie credenciais expostas.
- Remova certificados e segredos antigos somente após concluir a troca.

## Validação

Depois da execução, confira:

1. **Microsoft Entra ID › App registrations**: nome e IDs do aplicativo;
2. **Certificates & secrets**: validade do segredo e certificado;
3. **API permissions**: status de consentimento;
4. **Subscriptions / Management groups › Access control (IAM)**: roles atribuídas;
5. **Roles and administrators › Global Reader**: atribuição exigida pelo modelo.

## Solução de problemas

| Sintoma | Causa provável | Ação |
|---|---|---|
| `az não encontrado` | Azure CLI ausente ou fora do PATH | Instale o Azure CLI e abra um novo PowerShell. |
| Role não atribuída | Falta Owner ou User Access Administrator | Solicite permissão no escopo correto. |
| Permissão sem consentimento | Falta privilégio administrativo | Use Global Administrator ou Privileged Role Administrator. |
| Global Reader não atribuído | Falta privilégio de diretório | Atribua manualmente em Roles and administrators. |
| App já existente | Reutilização pelo nome | Confirme o App Registration antes de gerar credenciais. |
| Script bloqueado pelo PowerShell | Arquivo marcado como download da internet | Inspecione e execute `Unblock-File`. |

## Documentação

- [Manual visual HTML](service-principal.html)
- [Wiki — Página inicial](wiki/Home.md)
- [Wiki — Instalação](wiki/Instalacao.md)
- [Wiki — Modelos e permissões](wiki/Modelos-e-Permissoes.md)
- [Wiki — Certificados](wiki/Certificados.md)
- [Wiki — Segurança e solução de problemas](wiki/Seguranca-e-Solucao-de-Problemas.md)

## Contribuição

Altere o script, o manual e as páginas da wiki de forma consistente. Não adicione credenciais reais, IDs de tenant, segredos, senhas, PFX ou saídas de execução ao repositório.
