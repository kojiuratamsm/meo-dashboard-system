-- ============================================================
-- 追加SQL_27:有料(ワンタイムリンク)の申し込みが「Database error saving new user」で失敗するのを直す
-- ============================================================
-- 実行する場所:Supabase の SQL Editor
-- 何度実行しても問題ありません。このSQLを実行しただけでは、データは何も消えません。
--
-- 原因:
--  有料の申し込み(mapon_signup)の処理は、店舗を clients に追加したあと、その id を「数字(bigint)」の入れ物で受け取っていた
--  (追加SQL_21 以降)。本番の clients.id は uuid(文字の形)なので、「invalid input syntax for type bigint」で失敗し、
--  申し込みがすべて取り消されていた(ログイン用アカウントも、店舗も、リンクの「使用済み」も、何も残らない)。
--  Light の申し込み(mapon_light)は、この id を使わないので、影響を受けなかった。
--
-- 内容:
--  ・handle_mapon_signup(申し込みの処理)の「id を受け取る入れ物」を、文字(text)にする。
--    (returning id::text。uuid でも数字でも動く)。ほかの処理は、追加SQL_24 のものと同じ。
--  ・関数の実行権限や、トリガーの設定は、変わらない(create or replace のため)。
--
-- 実行の順番:このSQLだけで直ります(MEO_UPLOAD のアップロードは不要)。
-- ============================================================

create or replace function public.handle_mapon_signup()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_source text := meta->>'signup_source';
  v_company text := left(coalesce(nullif(trim(meta->>'company_name'), ''), '(店舗名未入力)'), 100);
  v_owner text := left(nullif(trim(meta->>'owner_name'), ''), 100);
  v_line text := left(nullif(trim(meta->>'line_name'), ''), 100);
  v_station text := left(nullif(trim(meta->>'nearest_station'), ''), 50);
  v_terms text := left(nullif(trim(meta->>'terms_version'), ''), 40);
  v_token text := meta->>'invite';
  v_invite public.neo_invites%rowtype;
  v_client_id text;   -- clients.id の型(uuid でも数字でも)に合わせず、文字として受け取る
begin
  if v_source = 'mapon_signup' then
    if v_token is null or v_token !~ '^[0-9a-f]{32,64}$' then raise exception 'invite_invalid' using errcode = 'P0001'; end if;
    select * into v_invite from public.neo_invites where token = v_token for update;
    if not found then raise exception 'invite_invalid' using errcode = 'P0001'; end if;
    if public.neo_invite_state(v_invite.used_at, v_invite.revoked_at, v_invite.expires_at) <> 'ok' then
      raise exception 'invite_%', public.neo_invite_state(v_invite.used_at, v_invite.revoked_at, v_invite.expires_at) using errcode = 'P0001';
    end if;
    insert into public.clients (auth_id, company_name, owner_name, email, plan, status, tier, terms_version, terms_agreed_at)
    values (new.id, v_company, v_owner, new.email, 'D', '稼働中', 'standard', v_terms, case when v_terms is not null then now() end)
    returning id::text into v_client_id;
    update public.neo_invites
       set used_at = now(), used_by = new.id, used_client_id = v_client_id::text, used_store = v_company, used_email = new.email
     where id = v_invite.id;
  elsif v_source = 'mapon_light' then
    if not public.neo_light_signup_status() then raise exception 'light_closed' using errcode = 'P0001'; end if;
    if public.neo_email_blocked(new.email) then raise exception 'light_email_blocked' using errcode = 'P0001'; end if;
    if v_line is null then raise exception 'line_name_required' using errcode = 'P0001'; end if;
    if v_terms is null then raise exception 'terms_required' using errcode = 'P0001'; end if;
    insert into public.clients (auth_id, company_name, owner_name, email, plan, status, tier, line_name, nearest_station, terms_version, terms_agreed_at)
    values (new.id, v_company, v_owner, new.email, 'D', '稼働中', 'light', v_line, v_station, v_terms, now());
  end if;
  return new;
end;
$$;
