# Fintay Worker

Proxy mínimo para manter a chave Fintay no servidor, fora do APK e do repositório.

## Configuração e publicação

1. Instale Node.js e Wrangler: `npm install -g wrangler`.
2. Entre na sua conta Cloudflare: `wrangler login`.
3. Dentro desta pasta, cadastre a chave sem colocá-la no código:
   `wrangler secret put FINTAY_API_KEY`
4. Publique:
   `wrangler deploy`
5. Copie a URL HTTPS gerada pelo Cloudflare.

No GitHub, abra **Settings → Secrets and variables → Actions → Variables** e crie:
- Nome: `FINTAY_PROXY_URL`
- Valor: URL HTTPS do Worker, sem barra no final.

Depois execute **Actions → Gerar APK Android → Run workflow**.

A chave Fintay fica exclusivamente como secret no Worker. Nunca coloque a chave diretamente no Flutter, no GitHub ou no APK.
