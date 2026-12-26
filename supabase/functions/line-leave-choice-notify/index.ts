/* 特休確認單的 LINE 通知（2026-12-26 候選，尚未部署）

   老闆在「特休確認與管理追蹤」按「用 LINE 通知」才會走到這裡，沒有排程、不會自動發。

   ⚠ 外面只能給「哪一張單、哪個版次」。收件人和文字都由資料庫決定，
     不接任意文字（line-push-test 就是因為能發任意訊息而在 2026-07-25 停掉）。
   ⚠ 誰能發由資料庫判斷：claim 用呼叫者自己的登入去跑，只有 leave_approvers 裡的老闆過得了。
     這裡不自己解 JWT、不自己認角色。
   ⚠ 每一筆發送都帶 X-Line-Retry-Key（＝那一筆的 id）。逾時或 5xx 用同一把鑰匙重送，
     LINE 收過就回 409，不會送出第二則。
   ⚠ LINE 回 200 只代表「LINE 收下了」。對方封鎖官方帳號時 LINE 一樣回 200，所以畫面不能寫「已收到」。
   ⚠ 回給瀏覽器的只有結果，不含 LINE 使用者代碼，也不含 LINE 的原始錯誤內容。

   body: { caseId:'lvc-…', revision:0 } */
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const J = (o: unknown, s = 200) =>
  new Response(JSON.stringify(o), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const codeOf = (m: unknown) => (String(m || '').match(/(?:LEAVE|HR08)\.[A-Z_]+/) || [])[0] || '';

/* 打一次 LINE。回傳 HTTP 狀態；連線中斷或逾時回 0 */
async function pushOnce(token: string, key: string, to: string, text: string): Promise<number> {
  const ac = new AbortController();
  const t = setTimeout(() => ac.abort(), 8000);
  try {
    const r = await fetch('https://api.line.me/v2/bot/message/push', {
      method: 'POST', signal: ac.signal,
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token, 'X-Line-Retry-Key': key },
      body: JSON.stringify({ to, messages: [{ type: 'text', text }] }),
    });
    try { await r.body?.cancel(); } catch (_) { /* 內容不需要 */ }
    return r.status;
  } catch (_) { return 0; } finally { clearTimeout(t); }
}
const resultOf = (http: number) =>
  (http >= 200 && http < 300) || http === 409 ? 'sent' : (http >= 400 && http < 500) ? 'failed' : 'unknown';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return J({ ok: false, code: 'METHOD' }, 405);
  try {
    const b = await req.json().catch(() => ({} as any));
    const caseId = String(b?.caseId || '');
    const revision = b?.revision;
    if (!caseId || caseId.length > 100 || !Number.isInteger(revision) || revision < 0) return J({ ok: false, code: 'LEAVE.BAD_ARGS' });

    const url = Deno.env.get('SUPABASE_URL') || '';
    const skey = Deno.env.get('SERVICE_ROLE_KEY') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
    const token = Deno.env.get('LINE_CHANNEL_ACCESS_TOKEN') || '';
    const akey = req.headers.get('apikey') || Deno.env.get('SUPABASE_ANON_KEY') || '';
    const auth = req.headers.get('Authorization') || '';
    if (!url || !skey || !akey) return J({ ok: false, code: 'NO_KEYS' });
    if (!token) return J({ ok: false, code: 'NO_TOKEN' });      // 先擋，免得搶下一筆又發不出去
    if (!/^Bearer\s+\S+/i.test(auth)) return J({ ok: false, code: 'LEAVE.FORBIDDEN' }, 401);

    const noStore = { auth: { persistSession: false, autoRefreshToken: false } };
    const asCaller = createClient(url, akey, { ...noStore, global: { headers: { Authorization: auth } } });
    const admin = createClient(url, skey, noStore);

    const claim = await asCaller.rpc('fn_leave_choice_line_claim', { p_case: caseId, p_revision: revision });
    if (claim.error) return J({ ok: false, code: codeOf(claim.error.message) || 'CLAIM_FAILED' });
    const sendId = String((claim.data as any)?.sendId || '');
    if (!sendId) return J({ ok: false, code: 'CLAIM_FAILED' });

    const finish = async (result: string, http: number | null) => {
      const r = await admin.rpc('fn_leave_choice_line_finish', { p_send: sendId, p_result: result, p_http: http });
      if (r.error) console.error('finish failed', codeOf(r.error.message));
      return !r.error;
    };

    const pl = await admin.rpc('fn_leave_choice_line_payload', { p_send: sendId });
    if (pl.error || (pl.data as any)?.go !== true) {
      await finish('failed', null);        // 還沒打 LINE，可以放心記成沒送
      return J({ ok: false, code: pl.error ? 'PAYLOAD_FAILED' : 'LEAVE.STALE' });
    }
    const { to, text } = pl.data as { to: string; text: string };

    let http = await pushOnce(token, sendId, to, text);
    if (resultOf(http) === 'unknown') { await new Promise((r) => setTimeout(r, 1500)); http = await pushOnce(token, sendId, to, text); }
    const result = resultOf(http);
    const saved = await finish(result, http || null);
    return J({ ok: result === 'sent', code: result === 'sent' ? null : result === 'failed' ? 'LINE_REJECTED' : 'LINE_UNKNOWN', http: http || null, saved });
  } catch (e) {
    console.error('line-leave-choice-notify', (e as Error)?.name);
    return J({ ok: false, code: 'SERVER_ERROR' }, 500);
  }
});
