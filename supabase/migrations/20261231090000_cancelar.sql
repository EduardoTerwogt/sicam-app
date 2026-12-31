-- Cancelar lo que falta de los productos elegidos de un folio, o de todos (#60). Lo ya entregado no cambia.
-- Todos o ninguno. Lo ya cancelado se omite: repetir el envío no falla ni cancela de más.
create function cancelar(folio_pedido text, productos uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare de_folio uuid;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cancelar' using errcode = '42501';
  end if;
  select id into de_folio from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;
  if not coalesce(productos <@ array(select partida_id from public.partidas_estado where folio_id = de_folio), false) then
    raise exception 'Un producto no es de este folio';
  end if;
  if exists (select from public.partidas_estado
      where folio_id = de_folio and partida_id = any (productos) and not pendiente and not con_cancelacion) then
    raise exception 'Un producto ya se entregó. Regresa y revisa qué falta.';
  end if;
  insert into public.cancelaciones (folio_id, partida_id) -- Las piezas las pone completar_piezas().
    select folio_id, partida_id from public.partidas_estado
    where folio_id = de_folio and partida_id = any (productos) and pendiente;
end $$;
revoke execute on function cancelar(text, uuid[]) from public, anon, authenticated;
grant execute on function cancelar(text, uuid[]) to authenticated;
