import { CATEGORIAS_COM_TAMANHO, type Produto, type Status, type Tamanho, type Tipo } from "./tipos";

export const temTamanho = (p: Pick<Produto, "categoria">) => CATEGORIAS_COM_TAMANHO.includes(p.categoria);

/** "M" → "15cm", "G" → "30cm". */
export const rotuloTamanho = (t: Tamanho) => (t === "M" ? "15cm" : "30cm");

/** Sufixo para mostrar o tamanho ao lado do nome: " (15cm)" ou "". */
export const sufixoTamanho = (t: Tamanho | null | undefined) => (t ? ` (${rotuloTamanho(t)})` : "");

export function precoUnitario(p: Produto, t: Tamanho | null): number {
  if (temTamanho(p)) {
    if (!t) throw new Error(`${p.nome} precisa de tamanho`);
    return (t === "M" ? p.preco_m : p.preco_g) ?? 0;
  }
  if (t) throw new Error(`${p.nome} não tem tamanho`);
  return p.preco ?? 0;
}

export function calcularTotal(itens: { precoUnitario: number; quantidade: number }[]): number {
  const centavos = itens.reduce((soma, i) => soma + Math.round(i.precoUnitario * 100) * i.quantidade, 0);
  return centavos / 100;
}

const TRANSICOES: Record<Status, Status[]> = {
  recebido: ["preparando", "cancelado"],
  preparando: ["pronto", "cancelado"],
  pronto: ["entregue"],
  entregue: [],
  cancelado: [],
};

export function proximosStatus(s: Status): Status[] {
  return TRANSICOES[s];
}

const ROTULOS: Record<Status, string> = {
  recebido: "Recebido",
  preparando: "Preparando",
  pronto: "Pronto",
  entregue: "Entregue",
  cancelado: "Cancelado",
};

export function rotuloStatus(s: Status, tipo: Tipo): string {
  if (s === "pronto" && tipo === "Entrega") return "Saiu para entrega";
  return ROTULOS[s];
}

/** "12,50" ou "12.50" → 12.5. Texto vazio ou inválido → null. */
export function lerPreco(t: string): number | null {
  const limpo = t.trim().replace(/^R\$\s*/, "");
  if (!/^\d+([.,]\d{1,2})?$/.test(limpo)) return null;
  return Number(limpo.replace(",", "."));
}

/** 12.5 → "12,50" (para preencher o campo de preço). */
export const precoParaCampo = (v: number | null) => (v == null ? "" : v.toFixed(2).replace(".", ","));

export function formatarBRL(v: number): string {
  return v.toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
}
