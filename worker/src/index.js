const FINTAY_API = "https://api.fintay.com.br/v1";
const ALLOWED_CLASSES = new Set(["acao", "unit", "fii"]);

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (request.method !== "GET") {
      return json({ success: false, error: "Method not allowed" }, 405);
    }

    if (!env.FINTAY_API_KEY) {
      return json({ success: false, error: "Server is not configured" }, 503);
    }

    let upstream;
    if (url.pathname === "/b3/tickers") {
      const assetClass = url.searchParams.get("asset_class") || "";
      const search = (url.searchParams.get("search") || "").trim();
      const page = Number(url.searchParams.get("page") || "1");
      const perPage = Number(url.searchParams.get("per_page") || "100");

      if (!ALLOWED_CLASSES.has(assetClass)) {
        return json({ success: false, error: "Invalid asset_class" }, 400);
      }
      if (!search || search.length > 80) {
        return json({ success: false, error: "Invalid search" }, 400);
      }
      if (!Number.isInteger(page) || page < 1 || page > 1000) {
        return json({ success: false, error: "Invalid page" }, 400);
      }
      if (!Number.isInteger(perPage) || perPage < 1 || perPage > 100) {
        return json({ success: false, error: "Invalid per_page" }, 400);
      }

      upstream = new URL(FINTAY_API + "/b3/tickers");
      upstream.searchParams.set("asset_class", assetClass);
      upstream.searchParams.set("search", search);
      upstream.searchParams.set("page", String(page));
      upstream.searchParams.set("per_page", String(perPage));
    } else if (url.pathname === "/live/quotes") {
      const rawTickers = url.searchParams.get("tickers") || "";
      const tickers = [...new Set(rawTickers.split(",").map((t) => t.trim().toUpperCase()).filter(Boolean))];

      if (tickers.length < 1 || tickers.length > 20 ||
          tickers.some((ticker) => !/^[A-Z0-9]{4,12}$/.test(ticker))) {
        return json({ success: false, error: "Invalid tickers; maximum is 20" }, 400);
      }

      upstream = new URL(FINTAY_API + "/live/quotes");
      upstream.searchParams.set("tickers", tickers.join(","));
    } else {
      return json({ success: false, error: "Not found" }, 404);
    }

    try {
      const response = await fetch(upstream, {
        method: "GET",
        headers: {
          "X-API-Key": env.FINTAY_API_KEY,
          "Accept": "application/json",
        },
        signal: AbortSignal.timeout(15000),
      });

      return new Response(await response.text(), {
        status: response.status,
        headers: {
          ...corsHeaders(),
          "Content-Type": response.headers.get("Content-Type") || "application/json",
          "Cache-Control": "no-store",
        },
      });
    } catch {
      return json({ success: false, error: "Upstream unavailable" }, 502);
    }
  },
};

function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Cache-Control": "no-store",
  };
}

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders(), "Content-Type": "application/json" },
  });
}
