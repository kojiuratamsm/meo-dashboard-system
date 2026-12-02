-- ============================================================
-- 追加SQL_26:アンケートの回答を、あとから直せるようにする
-- ============================================================
-- お客様が、AIの文章の画面から「アンケートに戻る」で回答を直したとき、
-- 新しい回答として増やさずに、同じ回答を更新するための関数です。
--
--  ・直せるのは、回答を送ってから1日以内で、口コミの操作(「クチコミ協力をする」「投稿せずに次へ進む」)をする前だけ。
--  ・回答の確認の中身(必須・選択肢・星の数など)は、送信のときと同じ。
--  ・回答の持ち主だけが分かる「回答の鍵」(action_token)が合わないと更新できない。
--
-- 実行の順番:このSQLを実行してから、survey.html と survey-page.js をアップロードしてください。
-- (実行する前にアップロードしても動きます。その間は、直した回答が新しい回答として送り直され、回答が2件になります)
-- 何度実行しても問題ありません。
-- ============================================================

create or replace function public.neo_update_survey_answers(p_response_id uuid, p_token uuid, p_answers jsonb)
returns boolean language plpgsql volatile security definer set search_path = public as $$
declare
  v_resp public.neo_survey_responses%rowtype;
  v_survey public.neo_surveys%rowtype;
  v_clean jsonb := '{}'::jsonb;
  v_star smallint;
  q jsonb;
  v_qid text; v_type text; v_required boolean; v_val jsonb; v_ids text[]; v_max int;
begin
  select * into v_resp from public.neo_survey_responses
   where id = p_response_id and action_token = p_token and submitted_at > now() - interval '1 day';
  if not found then
    raise exception 'response_not_found' using errcode = 'P0001';
  end if;
  -- 口コミの操作をしたあと(協力した・しない)は、直せない
  if v_resp.review_action is not null then
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  select * into v_survey from public.neo_surveys
   where id = v_resp.survey_id and is_published and deleted_at is null;
  if not found then
    raise exception 'survey_not_available' using errcode = 'P0001';
  end if;
  if p_answers is null or jsonb_typeof(p_answers) <> 'object' then
    raise exception 'invalid_answers' using errcode = 'P0001';
  end if;

  -- 設問ごとの入力チェック(設問にない項目は保存しない。送信のときと同じ)
  for q in select * from jsonb_array_elements(v_survey.questions) loop
    v_qid := q->>'id';
    v_type := q->>'type';
    v_required := coalesce((q->>'required')::boolean, false);
    v_val := p_answers -> v_qid;
    select coalesce(array_agg(o->>'id'), '{}') into v_ids from jsonb_array_elements(coalesce(q->'options', '[]'::jsonb)) o;

    if v_val is null or v_val = 'null'::jsonb
       or (jsonb_typeof(v_val) = 'string' and trim(v_val #>> '{}') = '')
       or (jsonb_typeof(v_val) = 'array' and jsonb_array_length(v_val) = 0) then
      if v_required then raise exception 'required_missing:%', v_qid using errcode = 'P0001'; end if;
      continue;
    end if;

    if v_type in ('short_text', 'long_text') then
      v_max := case when v_type = 'short_text' then 200 else 2000 end;
      if jsonb_typeof(v_val) <> 'string' or char_length(v_val #>> '{}') > v_max then
        raise exception 'invalid_value:%', v_qid using errcode = 'P0001';
      end if;
      v_clean := v_clean || jsonb_build_object(v_qid, trim(v_val #>> '{}'));
    elsif v_type in ('single', 'dropdown') then
      if jsonb_typeof(v_val) <> 'string' or not ((v_val #>> '{}') = any (v_ids)) then
        raise exception 'invalid_value:%', v_qid using errcode = 'P0001';
      end if;
      v_clean := v_clean || jsonb_build_object(v_qid, v_val);
    elsif v_type = 'multi' then
      if jsonb_typeof(v_val) <> 'array'
         or exists (select 1 from jsonb_array_elements(v_val) e
                    where jsonb_typeof(e) <> 'string' or not ((e #>> '{}') = any (v_ids))) then
        raise exception 'invalid_value:%', v_qid using errcode = 'P0001';
      end if;
      v_clean := v_clean || jsonb_build_object(v_qid, (select jsonb_agg(distinct e) from jsonb_array_elements(v_val) e));
    elsif v_type = 'stars' then
      if jsonb_typeof(v_val) <> 'number' or (v_val #>> '{}')::numeric not in (1, 2, 3, 4, 5) then
        raise exception 'invalid_value:%', v_qid using errcode = 'P0001';
      end if;
      v_clean := v_clean || jsonb_build_object(v_qid, (v_val #>> '{}')::int);
      if v_star is null then v_star := (v_val #>> '{}')::smallint; end if;
    end if;
  end loop;

  update public.neo_survey_responses set answers = v_clean, star_rating = v_star where id = v_resp.id;
  return true;
end;
$$;

revoke all on function public.neo_update_survey_answers(uuid, uuid, jsonb) from public;
grant execute on function public.neo_update_survey_answers(uuid, uuid, jsonb) to anon, authenticated;
