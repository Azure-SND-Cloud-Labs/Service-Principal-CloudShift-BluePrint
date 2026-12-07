# Modelos e permissões

## Escolha o menor modelo necessário

| Modelo | Reader | Cost Management Reader | Microsoft Graph | Certificado |
|---|:---:|:---:|:---:|:---:|
| 🟦 **Completo** | ✅ | ✅ | ✅ | ✅ |
| 🟩 **Somente FinOps** | — | ✅ | — | — |
| 🟧 **Avaliação on-premises** | ✅ | — | — | — |
| 🟪 **Segurança** | ✅ | — | ✅ | ✅ |

## Escopo

O script permite aplicar as roles em:

- um **management group**, afetando os escopos descendentes;
- uma ou mais **assinaturas**, separadas por vírgula;
- a assinatura atual, pressionando Enter.

> [!TIP]
> Use assinaturas explícitas quando o cliente deve limitar a análise a uma parte do ambiente.

## Acessos do Azure

<table>
<tr><th style="background:#2563eb;color:white">Role</th><th style="background:#2563eb;color:white">Finalidade</th></tr>
<tr><td><strong>Reader</strong></td><td>Leitura dos recursos, dependências, configurações e dados disponíveis pelo ARM.</td></tr>
<tr><td><strong>Cost Management Reader</strong></td><td>Consulta de informações de custos, sem autorização para alterar recursos.</td></tr>
</table>

## Acessos do Microsoft Graph

O modelo completo e o modelo Segurança podem conceder permissões de aplicativo para leitura de:

- usuários, diretório e organização;
- métodos de autenticação e auditoria;
- políticas e gerenciamento de roles;
- riscos de identidade;
- dispositivos e Intune;
- incidentes e alertas de segurança;
- revisões de acesso e recomendações;
- proteção de rede e identidades.

> [!NOTE]
> Uma permissão solicitada só fica utilizável depois do consentimento administrativo.

## Exchange.ManageAsApp e Global Reader

Quando o certificado é criado:

1. o script concede `Exchange.ManageAsApp`;
2. o script tenta atribuir o papel `Global Reader`;
3. qualquer falha fica registrada no relatório HTML.

> [!WARNING]
> Não substitua falhas específicas concedendo Contributor, Owner ou funções administrativas amplas.

[Voltar ao início](Home)
