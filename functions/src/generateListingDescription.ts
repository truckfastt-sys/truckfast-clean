import { onCall, HttpsError } from "firebase-functions/v2/https";

// Node 18+ has global fetch.

type Input = {
  title: string;
  category: string;
  condition: string;
  price?: number | null;
  extraNotes?: string | null;
  imageUrlOrDataUrl?: string | null;
};

function asString(v: unknown, field: string): string {
  if (typeof v !== "string") throw new HttpsError("invalid-argument", `Field '${field}' must be a string.`);
  const t = v.trim();
  if (!t) throw new HttpsError("invalid-argument", `Field '${field}' is required.`);
  return t;
}

function asOptionalString(v: unknown): string | undefined {
  if (v === null || v === undefined) return undefined;
  if (typeof v !== "string") return undefined;
  const t = v.trim();
  return t ? t : undefined;
}

function asOptionalNumber(v: unknown): number | undefined {
  if (v === null || v === undefined) return undefined;
  if (typeof v !== "number" || !Number.isFinite(v)) return undefined;
  return v;
}

function buildPrompt(input: Input): string {
  const lines: string[] = [];
  lines.push("Crie uma descrição curta (5 a 8 linhas) para o anúncio abaixo.");
  lines.push(`Título: ${input.title}`);
  lines.push(`Categoria: ${input.category}`);
  lines.push(`Condição: ${input.condition}`);
  if (typeof input.price === "number" && input.price > 0) lines.push(`Preço: R$ ${input.price.toFixed(2)}`);
  if (input.extraNotes && input.extraNotes.trim()) lines.push(`Observações: ${input.extraNotes.trim()}`);
  lines.push("Regras:");
  lines.push("- Não invente códigos/compatibilidade se não estiver explícito.");
  lines.push("- Cite o que é visível na imagem somente se tiver certeza.");
  lines.push("- Inclua um checklist rápido do que o comprador deve confirmar (ex.: compatibilidade, estado, entrega).");
  return lines.join("\n").trim();
}

export const generateListingDescription = onCall(
  {
    region: "southamerica-east1",
    timeoutSeconds: 25,
    memory: "256MiB",
  },
  async (request) => {
    // Require authenticated user to reduce abuse.
    if (!request.auth) throw new HttpsError("unauthenticated", "Faça login para gerar descrição por IA.");

    const key = process.env.OPENAI_API_KEY;
    if (!key) throw new HttpsError("failed-precondition", "OPENAI_API_KEY não configurada nas Secrets/Env da Function.");

    const data = (request.data ?? {}) as Record<string, unknown>;
    const input: Input = {
      title: asString(data.title, "title"),
      category: asString(data.category, "category"),
      condition: asString(data.condition, "condition"),
      price: asOptionalNumber(data.price),
      extraNotes: asOptionalString(data.extraNotes),
      imageUrlOrDataUrl: asOptionalString(data.imageUrlOrDataUrl),
    };

    const prompt = buildPrompt(input);
    const hasImage = !!input.imageUrlOrDataUrl;

    const messages: any[] = [
      {
        role: "system",
        content:
          "Você é um assistente de marketplace automotivo (pt-BR). Gere descrições claras, profissionais e honestas, sem prometer garantia, sem inventar marcas/modelos/compatibilidade. Evite emojis excessivos (no máximo 1) e não use markdown.",
      },
      {
        role: "user",
        content: hasImage
          ? [
              { type: "text", text: prompt },
              { type: "image_url", image_url: { url: input.imageUrlOrDataUrl } },
            ]
          : prompt,
      },
    ];

    const body = {
      model: "gpt-4o",
      temperature: 0.6,
      max_tokens: 280,
      messages,
    };

    const resp = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
    });

    const text = await resp.text();
    if (!resp.ok) {
      throw new HttpsError("internal", `OpenAI HTTP ${resp.status}: ${text}`);
    }

    let json: any;
    try {
      json = JSON.parse(text);
    } catch {
      throw new HttpsError("internal", `Resposta inválida do OpenAI: ${text.slice(0, 400)}`);
    }

    const content = json?.choices?.[0]?.message?.content;
    if (typeof content !== "string" || !content.trim()) {
      throw new HttpsError("internal", "OpenAI retornou conteúdo vazio.");
    }

    return {
      text: content.trim(),
      used: hasImage ? "openai_vision" : "openai_text",
    };
  }
);
