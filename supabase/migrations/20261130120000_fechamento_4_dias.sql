-- Fechamento do dia também de hoje até 4 dias atrás para vendedor e chefe (antes só hoje), como o Detalhado.
-- Quem está em Privacidade continua fora (private.privativo). Vários dias seguem sem valores abaixo da administração.
create or replace function private.relatorio_completo(p_de date, p_ate date, p_loja_toda boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.meu_role() >= 100, false)
      or (p_de = p_ate and p_de <= private.hoje() and p_de >= private.hoje() - 4)
$$;
