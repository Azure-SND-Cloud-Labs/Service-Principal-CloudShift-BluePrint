# Segurança e solução de problemas

## 🔐 Proteção de credenciais

<table>
<tr><th style="background:#dc2626;color:white">Risco</th><th style="background:#dc2626;color:white">Proteção</th></tr>
<tr><td>Client Secret exibido no terminal</td><td>Copiar para cofre imediatamente e evitar capturas ou logs.</td></tr>
<tr><td>PFX contém a chave privada</td><td>Armazenar com criptografia e remover a cópia temporária.</td></tr>
<tr><td>Senha enviada com o PFX</td><td>Usar canais diferentes.</td></tr>
<tr><td>Credencial antiga permanece válida</td><td>Revogar somente após concluir e validar a rotação.</td></tr>
</table>

> [!CAUTION]
> O relatório HTML contém dados sensíveis. O Client Secret e a senha do PFX ficam visualmente ocultos, mas continuam no conteúdo do arquivo.

## ❌ Problemas comuns

| Mensagem ou sintoma | Causa provável | Correção |
|---|---|---|
| `az não encontrado` | Azure CLI ausente ou fora do PATH | Instale/repare o CLI e abra outro PowerShell. |
| Falha ao atribuir Reader | Falta Owner ou User Access Administrator | Peça acesso no escopo correto. |
| Permissão sem consentimento | Falta administrador do tenant | Use Global Administrator ou Privileged Role Administrator. |
| Global Reader não atribuído | Falta permissão de diretório | Atribua manualmente em Roles and administrators. |
| Exchange indisponível | Tenant sem Exchange Online | Avalie se essa integração é necessária. |
| App já existente | Nome encontrado no tenant | Confirme que é o aplicativo correto. |
| Arquivo bloqueado | Download marcado pela internet | Inspecione o script e execute `Unblock-File`. |

## ✅ Checklist final

- [ ] Tenant correto confirmado
- [ ] Assinaturas ou management group confirmados
- [ ] Modelo de menor privilégio selecionado
- [ ] Secret salvo no cofre
- [ ] PFX e senha armazenados separadamente
- [ ] Roles do Azure validadas
- [ ] Permissões do Graph concedidas
- [ ] Global Reader validado, quando aplicável
- [ ] Certificado e segredo registrados para renovação
- [ ] Cópias temporárias removidas

## 🧯 Resposta a exposição

Se uma credencial for publicada, copiada para log ou enviada ao canal errado:

1. revogue imediatamente o segredo ou certificado;
2. gere uma nova credencial;
3. atualize o cofre e as dependências;
4. examine acessos e logs do Entra;
5. remova cópias inseguras;
6. revise o incidente conforme a política da organização.

[Voltar ao início](Home)
