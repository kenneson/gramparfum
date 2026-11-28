"use client";

import { useCallback, type ReactNode } from "react";
import { createClient } from "@/lib/supabase/client";
import { useData } from "@/lib/use-data";
import { Field, Select } from "@/components/ui";

// Situação de cada pessoa na loja, para os filtros "Ativos / Inativos / Todos".
// Ativo = pessoa ativa na empresa e ativa nesta loja. Quem saiu, foi desligado ou excluído (excluido-…) é inativo.
export type Situacao = "todos" | "ativos" | "inativos";
export type Equipe = Map<string, { nome: string; ativo: boolean }>;

const supabase = createClient();

export function useEquipe(lojaId: number | null) {
  const buscar = useCallback(async (): Promise<Equipe> => {
    if (!lojaId) return new Map();
    const { data } = await supabase
      .from("loja_membros")
      .select("ativo, profiles!inner(id, nome, ativo, usuario)")
      .eq("loja_id", lojaId);
    type M = { ativo: boolean; profiles: { id: string; nome: string; ativo: boolean; usuario: string } };
    return new Map(
      ((data ?? []) as unknown as M[]).map((m) => [
        m.profiles.id,
        {
          nome: m.profiles.nome,
          ativo: m.ativo && m.profiles.ativo && !m.profiles.usuario.startsWith("excluido-"),
        },
      ]),
    );
  }, [lojaId]);
  const [equipe] = useData(buscar);
  return equipe;
}

// Fora da equipe da loja (vendeu e foi tirado da loja) conta como inativo
export const ativoNa = (equipe: Equipe | undefined, id: string) => equipe?.get(id)?.ativo ?? false;

export const passa = (sit: Situacao, ativo: boolean) =>
  sit === "todos" || (sit === "ativos") === ativo;

export function FiltroSituacao({
  value,
  onChange,
  label = "Vendedores",
  className,
}: {
  value: Situacao;
  onChange: (s: Situacao) => void;
  label?: string;
  className?: string;
}) {
  return (
    <Field label={label} className={className}>
      <Select value={value} onChange={(e) => onChange(e.target.value as Situacao)}>
        <option value="todos">Ativos e inativos</option>
        <option value="ativos">Só ativos</option>
        <option value="inativos">Só inativos</option>
      </Select>
    </Field>
  );
}

// <option>s de pessoas separadas em "Ativos" e "Inativos" (só os grupos que a situação permite)
export function OpcoesPessoas({
  pessoas,
  situacao = "todos",
}: {
  pessoas: { id: string; nome: string; ativo: boolean }[];
  situacao?: Situacao;
}): ReactNode {
  const grupo = (ativo: boolean) =>
    pessoas.filter((p) => p.ativo === ativo).sort((a, b) => a.nome.localeCompare(b.nome));
  return (
    <>
      {passa(situacao, true) && grupo(true).length > 0 && (
        <optgroup label="Ativos">
          {grupo(true).map((p) => (
            <option key={p.id} value={p.id}>
              {p.nome}
            </option>
          ))}
        </optgroup>
      )}
      {passa(situacao, false) && grupo(false).length > 0 && (
        <optgroup label="Inativos">
          {grupo(false).map((p) => (
            <option key={p.id} value={p.id}>
              {p.nome} (inativo)
            </option>
          ))}
        </optgroup>
      )}
    </>
  );
}
