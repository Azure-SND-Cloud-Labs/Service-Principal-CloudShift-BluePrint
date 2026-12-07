# Certificados PFX

## Para que serve

Algumas integrações do Microsoft 365 exigem autenticação app-only com certificado. O script:

1. gera um certificado autoassinado RSA 2048;
2. salva a chave privada em um arquivo PFX;
3. envia somente a chave pública ao App Registration;
4. configura `Exchange.ManageAsApp`;
5. tenta atribuir `Global Reader`.

```mermaid
flowchart LR
    A["🔐 Gerar PFX"] --> B["⬆️ Enviar chave pública"]
    B --> C["🛡️ Exchange.ManageAsApp"]
    C --> D["👁️ Global Reader"]
    A --> E["🔑 Guardar PFX + senha"]
```

## Criar ou renovar

Execute o script e escolha a opção `2`:

```text
2) Gerar certificado (.pfx) para um service principal existente
```

Responda:

1. nome do app;
2. Client ID, opcionalmente;
3. caminho de saída do PFX;
4. validade em meses;
5. estratégia de senha.

## Opções de senha

| Opção | Recomendação |
|---|---|
| 🔐 Senha aleatória | Recomendada para a maioria dos cenários. |
| ✍️ Senha escolhida | Use apenas uma senha forte gerada por cofre. |
| ⚠️ Sem senha | Evite; qualquer pessoa com o PFX possui a chave. |

## Processo de rotação

```text
1. Gerar novo PFX
2. Validar autenticação com o novo certificado
3. Distribuir o PFX e a senha em canais separados
4. Remover a cópia local quando estiver protegida
5. Depois da troca, revogar o certificado anterior
```

> [!NOTE]
> O script usa `--append`; certificados existentes continuam presentes até que sejam removidos conscientemente.

## Validação

Confira no portal:

- **App registrations › Certificates & secrets › Certificates**;
- **API permissions › Office 365 Exchange Online**;
- **Roles and administrators › Global Reader**.

[Voltar ao início](Home)
