# API do CARTEIRA DE ATIVOS

Este Cloudflare Worker funciona como intermediário entre o aplicativo e a Fintay. A chave da Fintay fica somente como secret no Cloudflare: ela não é armazenada no Flutter, no GitHub ou dentro do APK.

## Publicar o Worker

1. Instale Node.js e Wrangler: `npm install -g wrangler`.
2. Entre na Cloudflare: `wrangler login`.
3. Na pasta `worker`, cadastre a chave diretamente no cofre de secrets:
   `wrangler secret put FINTAY_API_KEY`
4. Cole a chave da Fintay no terminal quando o Wrangler solicitar. Não a envie pelo chat nem a coloque em arquivos.
5. Publique:
   `wrangler deploy`
6. Copie a URL HTTPS do Worker apresentada pelo Wrangler.

## Configurar o APK

No GitHub, abra **Settings → Secrets and variables → Actions → Variables** e crie uma variável:

- Nome: `FINTAY_PROXY_URL`
- Valor: URL HTTPS do Worker, sem barra no final.

Depois execute **Actions → Gerar APK Android → Run workflow**.

A URL do Worker não é uma chave secreta. A chave da Fintay nunca deve ser cadastrada como variável de build, secret do APK ou valor `--dart-define`.

## Rotas permitidas

- `GET /b3/tickers?asset_class=acao&search=PETR&per_page=100&page=1`
- `GET /b3/tickers?asset_class=unit&search=TAEE&per_page=100&page=1`
- `GET /b3/tickers?asset_class=fii&search=TRXF&per_page=100&page=1`
- `GET /live/quotes?tickers=PETR4,TRXF11`

A rota de cotações aceita no máximo 20 tickers por chamada. O Worker valida os parâmetros e encaminha apenas essas duas rotas à Fintay.

## Proteção adicional

O endpoint do Worker é acessível pela internet e a URL incorporada no APK pode ser descoberta. A chave da Fintay continua protegida no servidor, mas isso não impede terceiros de tentar consumir a API através do Worker. Antes de distribuir o aplicativo publicamente, configure regras de rate limiting/WAF no Cloudflare e monitore o consumo. Não trate a URL do Worker como segredo.
