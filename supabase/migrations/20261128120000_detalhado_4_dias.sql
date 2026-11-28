-- Detalhado dos últimos 4 dias para vendedor e chefe: escolhem um dia de hoje até 4 dias atrás e veem as vendas
-- (com valores) de toda a equipe da loja — as próprias e as dos colegas. Quem o admin do sistema marcou em
-- Privacidade continua fora (private.privativo; a própria pessoa ainda vê as dela).
-- Fechamento do dia (p_loja_toda) continua só hoje abaixo da administração. Combos, Produtos: só quantidades, qualquer período.

-- true = mostra valores (e, abaixo do chefe, as vendas dos colegas) neste período
create function private.relatorio_completo(p_de date, p_ate date, p_loja_toda boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.meu_role() >= 100, false)
      or (p_de = p_ate
          and p_de <= private.hoje()
          and p_de >= private.hoje() - case when p_loja_toda then 0 else 4 end)
$$;
revoke all on function private.relatorio_completo(date, date, boolean) from public, anon;
grant execute on function private.relatorio_completo(date, date, boolean) to authenticated;

create or replace function public.relatorio_vendas(p_loja_id bigint, p_de date, p_ate date, p_loja_toda boolean default false)
returns jsonb
language sql stable security definer set search_path = '' as $$
  with ctx as (
    select private.meu_role() as role, private.relatorio_completo(p_de, p_ate, p_loja_toda) as completo
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', v.id,
           'created_at', v.created_at,
           'anulada', v.anulada,
           'anulacao', case when v.anulada then jsonb_build_object(
             'motivo', v.motivo_anulacao, 'por', an.nome, 'em', v.anulada_em) end,
           'vendedor_id', v.vendedor_id,
           'total', case when ctx.completo then v.total end,
           'troco', case when ctx.completo then v.troco end,
           'devolvido', case when ctx.completo then (
             select coalesce(sum(d.valor), 0) from public.devolucoes d
             where d.venda_id = v.id and d.devolve_valor and d.desfeita_em is null) end,
           'vendedor', jsonb_build_object('nome', vd.nome),
           'operador', case when op.id is not null then jsonb_build_object('nome', op.nome) end,
           'venda_itens', (
             select coalesce(jsonb_agg(jsonb_build_object(
                      'produto_id', i.produto_id,
                      'preco', case when ctx.completo then i.preco end,
                      'quantidade', i.quantidade,
                      'valor_combo', i.valor_combo,
                      'produtos', jsonb_build_object('nome', pr.nome)) order by i.id), '[]'::jsonb)
             from public.venda_itens i join public.produtos pr on pr.id = i.produto_id
             where i.venda_id = v.id),
           'venda_pagamentos', case when ctx.completo then (
             select coalesce(jsonb_agg(jsonb_build_object('forma', g.forma, 'valor', g.valor, 'comentario', g.comentario)
                                       order by g.id), '[]'::jsonb)
             from public.venda_pagamentos g
             where g.venda_id = v.id) else '[]'::jsonb end
         ) order by v.created_at), '[]'::jsonb)
  from ctx
  cross join public.vendas v
  join public.profiles vd on vd.id = v.vendedor_id
  left join public.profiles op on op.id = v.created_by
  left join public.profiles an on an.id = v.anulada_por
  where v.loja_id = p_loja_id
    and private.acessa_loja(p_loja_id)
    and (ctx.role >= 90 or v.vendedor_id = (select auth.uid()) or ctx.completo)
    and not private.privativo(v.loja_id, v.vendedor_id, p_loja_toda)
    and v.created_at >= p_de::timestamp at time zone 'America/Sao_Paulo'
    and v.created_at < (p_ate + 1)::timestamp at time zone 'America/Sao_Paulo'
$$;

create or replace function public.relatorio_caixa(p_loja_id bigint, p_de date, p_ate date, p_loja_toda boolean default false)
returns jsonb
language sql stable security definer set search_path = '' as $$
  with ctx as (
    select private.meu_role() as role, private.relatorio_completo(p_de, p_ate, p_loja_toda) as completo
  )
  select jsonb_build_object(
    'devolucoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', d.id,
               'created_at', d.created_at,
               'venda_id', d.venda_id,
               'vendedor_id', v.vendedor_id,
               'vendedor', vd.nome,
               'por', pf.nome,
               'motivo', d.motivo,
               'volta_estoque', d.volta_estoque,
               'devolve_valor', d.devolve_valor,
               'forma', case when ctx.completo then d.forma end,
               'valor', case when ctx.completo then d.valor end,
               'desfeita', d.desfeita_em is not null,
               'itens', (select coalesce(jsonb_agg(jsonb_build_object(
                                  'produto_id', di.produto_id, 'nome', pr.nome, 'quantidade', di.quantidade,
                                  'valor_combo', di.valor_combo) order by di.id), '[]'::jsonb)
                         from public.devolucao_itens di join public.produtos pr on pr.id = di.produto_id
                         where di.devolucao_id = d.id)
             ) order by d.created_at), '[]'::jsonb)
      from public.devolucoes d
      join public.vendas v on v.id = d.venda_id
      join public.profiles vd on vd.id = v.vendedor_id
      left join public.profiles pf on pf.id = d.created_by
      where d.loja_id = p_loja_id
        and (ctx.role >= 90 or d.created_by = (select auth.uid()) or v.vendedor_id = (select auth.uid())
             or ctx.completo)
        and not private.privativo(d.loja_id, v.vendedor_id, p_loja_toda)
        and d.created_at >= p_de::timestamp at time zone 'America/Sao_Paulo'
        and d.created_at < (p_ate + 1)::timestamp at time zone 'America/Sao_Paulo'),
    'recuperacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', r.id,
               'created_at', r.created_at,
               'tipo', r.tipo,
               'forma', r.forma,
               'valor', r.valor,
               'quantidade', case when ctx.role >= 100 then r.quantidade end,
               'produto', case when ctx.role >= 100 then pr.nome end,
               'pessoa', case when ctx.role >= 100 then rp.nome end
             ) order by r.created_at), '[]'::jsonb)
      from public.recuperacoes r
      join public.produtos pr on pr.id = r.produto_id
      left join public.profiles rp on rp.id = r.responsavel_id
      where ctx.completo and (ctx.role >= 90 or p_loja_toda)
        and r.loja_id = p_loja_id and r.desfeita_em is null
        and (ctx.role >= 100 or r.tipo = 'valor')
        and r.created_at >= p_de::timestamp at time zone 'America/Sao_Paulo'
        and r.created_at < (p_ate + 1)::timestamp at time zone 'America/Sao_Paulo'))
  from ctx
  where private.acessa_loja(p_loja_id)
$$;
