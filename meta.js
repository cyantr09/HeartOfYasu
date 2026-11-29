// 칭호·기록 저장. 로그인 전에는 이 브라우저에, 로그인하면 Supabase에도 저장한다.
const Meta = (() => {
  const KEY = 'yasu-profile-v1';
  const blank = () => ({ owner: null, titles: {}, best: 0, runs: 0, warWins: 0 });
  let data = blank(), db = null, user = null, synced = false;

  const num = v => (Number.isFinite(+v) && +v > 0 ? +v : 0);
  const better = (a, b) => (!b || (a && a.score >= b.score) ? a || null : b);
  // 두 기록을 합칠 때 큰 값을 남기므로, 같은 기록을 여러 번 합쳐도 늘어나지 않는다
  function merge(a, b) {
    const titles = { ...a.titles };
    Object.entries(b.titles || {}).forEach(([k, n]) => titles[k] = Math.max(num(titles[k]), num(n)));
    return { owner: a.owner, titles, best: Math.max(num(a.best), num(b.best)),
      runs: Math.max(num(a.runs), num(b.runs)), warWins: Math.max(num(a.warWins), num(b.warWins)),
      bestRun: better(a.bestRun, b.bestRun) };
  }
  function loadLocal() {
    try { data = { ...blank(), ...JSON.parse(localStorage.getItem(KEY) || '{}') }; } catch { data = blank(); }
  }
  function saveLocal() { try { localStorage.setItem(KEY, JSON.stringify(data)); } catch {} }

  async function push() {
    if (!db || !user || !synced) return;
    const { error } = await db.from('profiles').upsert({ user_id: user.id, data, updated_at: new Date().toISOString() });
    if (error) toast('클라우드 저장 실패. 이 브라우저에는 저장됐습니다.');
  }
  async function pull() {
    const { data: row, error } = await db.from('profiles').select('data').eq('user_id', user.id).maybeSingle();
    // 불러오기에 실패하면 덮어쓰지 않는다
    if (error) return toast('클라우드 기록을 불러오지 못했습니다.');
    if (data.owner && data.owner !== user.id) data = blank(); // 다른 계정의 기록은 섞지 않음
    data = merge(data, row?.data || {});
    data.owner = user.id; synced = true; saveLocal(); await push();
    await Ranking.sync();
  }
  function button() {
    document.getElementById('auth').textContent = user ? '로그아웃' : '구글 로그인';
  }

  function init() {
    loadLocal();
    const c = window.CONFIG || {};
    if (!c.SUPABASE_URL || !c.SUPABASE_KEY || !window.supabase) return;
    db = window.supabase.createClient(c.SUPABASE_URL, c.SUPABASE_KEY);
    db.auth.onAuthStateChange((_event, session) => {
      const next = session?.user || null, changed = next?.id !== user?.id;
      user = next; button();
      if (changed) { synced = false; Ranking.closeGate(); if (user) setTimeout(() => { pull(); Ranking.ensureNick(); }, 0); }
    });
  }
  async function toggleAuth() {
    if (!db) return toast('구글 로그인은 아직 준비 중입니다.');
    if (user) {
      await push();
      const { error } = await db.auth.signOut();
      if (error) return toast('로그아웃 실패');
      data = blank(); saveLocal(); return toast('로그아웃했습니다.');
    }
    if (!confirm('로그인하면 페이지가 이동해 진행 중인 판이 초기화됩니다. 계속할까요?')) return;
    const { error } = await db.auth.signInWithOAuth({ provider: 'google',
      options: { redirectTo: location.origin + location.pathname } });
    if (error) toast('로그인 실패: ' + error.message);
  }

  function record(title, assets, run) {
    if (run) data.bestRun = better(data.bestRun, { score: Math.max(0, Math.round(run.score)), risk: run.risk, title });
    data.titles[title] = num(data.titles[title]) + 1;
    data.best = Math.max(data.best, Math.round(assets)); data.runs++;
    saveLocal(); push(); Ranking.sync();
  }
  function warWin() { data.warWins++; saveLocal(); push(); }
  const warUnlocked = () => Object.keys(data.titles).some(t => t.includes('도박꾼') || t.includes('파산'));

  function showTitles() {
    const el = document.getElementById('titles'), body = document.getElementById('titlesBody');
    body.innerHTML = '<h2 class="text-xl font-black mb-2">🏅 칭호 도감</h2><div id="tlist" class="text-sm space-y-1"></div><div id="tact"></div>';
    const list = document.getElementById('tlist');
    // 저장된 값은 외부 데이터이므로 textContent로만 출력
    const lines = Object.entries(data.titles).map(([t, n]) => `${t} ×${num(n)}`);
    (lines.length ? lines : ['아직 획득한 칭호가 없습니다.'])
      .concat(`플레이 ${num(data.runs)}판 · 최고 자산 $${num(data.best).toLocaleString()} · 전쟁 제패 ${num(data.warWins)}회`)
      .forEach(t => { const p = document.createElement('p'); p.textContent = t; list.appendChild(p); });
    document.getElementById('tact').innerHTML =
      (warUnlocked() ? '<button class="btn bg-rose-700 w-full mt-3" onclick="War.open()">🃏 꾼들의 전쟁 입장</button>'
        : '<p class="text-xs text-slate-400 mt-3">🔒 꾼들의 전쟁: 도박꾼 또는 파산 칭호를 얻으면 열립니다.</p>') +
      `<button class="btn w-full mt-2" onclick="document.getElementById('titles').classList.add('hidden')">닫기</button>`;
    el.classList.remove('hidden');
  }
  const session = () => ({ db, user }), bestRun = () => data.bestRun || null;
  return { session, bestRun, init, toggleAuth, record, warWin, warUnlocked, showTitles, merge };
})();
