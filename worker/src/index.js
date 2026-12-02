const FINTAY = "https://api.fintay.com.br/v1";
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "OPTIONS") return new Response(null,{status:204,headers:cors()});
    if (request.method !== "GET") return new Response("Method not allowed",{status:405,headers:cors()});
    if (!["/b3/tickers","/live/quotes"].includes(url.pathname)) return new Response("Not found",{status:404,headers:cors()});
    if (!env.FINTAY_API_KEY) return Response.json({success:false,error:"Server is not configured"},{status:503,headers:cors()});
    const upstream = new URL(FINTAY + url.pathname);
    for (const [k,v] of url.searchParams) upstream.searchParams.set(k,v);
    try {
      const r=await fetch(upstream,{headers:{"X-API-Key":env.FINTAY_API_KEY,"Accept":"application/json"},signal:AbortSignal.timeout(15000)});
      return new Response(await r.text(),{status:r.status,headers:{...cors(),"Content-Type":r.headers.get("Content-Type")||"application/json","Cache-Control":"no-store"}});
    } catch (_) { return Response.json({success:false,error:"Upstream unavailable"},{status:502,headers:cors()}); }
  }
};
function cors(){return {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Methods":"GET, OPTIONS","Access-Control-Allow-Headers":"Content-Type"};}
