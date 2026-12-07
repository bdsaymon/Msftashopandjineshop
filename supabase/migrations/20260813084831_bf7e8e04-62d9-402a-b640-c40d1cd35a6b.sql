create table if not exists public._topup_test(step text, result jsonb);
do $$
declare uid uuid; tid uuid; bal0 numeric; r1 jsonb; r2 jsonb;
begin
  select id, coalesce(balance,0) into uid, bal0 from public.profiles order by created_at limit 1;
  insert into public.wallet_topups(user_id, amount, method, sender, trx_id)
  values (uid, 25, 'bKash', '01700000000', 'SELFTEST999') returning id into tid;
  r1 := public.approve_wallet_topup(tid, null, 'selftest sms');
  r2 := public.approve_wallet_topup(tid, null, 'selftest sms');
  insert into public._topup_test values ('first', r1), ('second', r2);
  -- revert side effects
  perform set_config('app.allow_balance_write','1',true);
  update public.profiles set balance = bal0 where id = uid;
  perform set_config('app.allow_balance_write','',true);
  delete from public.wallet_topups where id = tid;
end $$;