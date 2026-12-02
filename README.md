# CARTEIRA DE ATIVOS

Aplicativo Flutter para acompanhar ações e fundos imobiliários da B3 usando a API da Fintay.

## Configuração da API

1. Abra o aplicativo.
2. Toque no ícone de chave na barra superior.
3. Cole sua chave pessoal da Fintay e toque em **Salvar**.
4. A chave é guardada no armazenamento seguro do Android pelo pacote `flutter_secure_storage`; ela não é escrita nos arquivos do projeto, no GitHub ou incorporada ao APK.
5. Ao pesquisar ativos ou atualizar cotações, o aplicativo consulta diretamente `https://api.fintay.com.br/v1` usando o cabeçalho `X-API-Key`.

Não coloque chaves de API em arquivos Dart, YAML, workflows, variáveis de compilação ou commits.

## Compilação

O GitHub Actions instala as dependências, executa `flutter analyze` e gera o APK. Nenhuma chave é necessária durante a compilação.

## Privacidade e segurança

A chave fica armazenada localmente no dispositivo. Como o aplicativo precisa enviar a chave à Fintay para autenticar as consultas, use somente uma chave pessoal e mantenha o aparelho protegido. Não compartilhe o APK com a chave já cadastrada no seu aparelho.
