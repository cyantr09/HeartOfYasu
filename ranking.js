// 닉네임 설정과 랭킹창. 다른 사람이 쓴 값은 반드시 textContent로만 출력한다.
const Ranking = (() => {
  const NICK = /^[가-힣A-Za-z0-9_]{2,12}$/;
  const $r = id => document.getElementById(id);
  let mine = null, busyNow = false;

  function el(tag, text, cls) {
    const e = document.createElement(tag);
    if (text !== undefined) e.textContent = text;
    if (cls) e.className = cls;
    return e;
  }
  function button(text, fn, cls = '') { const b = el('button', text, 'btn ' + cls); b.onclick = fn; return b; }

  async function fetchMine() {
    const { db, user } = Meta.session();
    if (!db || !user) return { row: null };
    const { data, error } = await db.from('rankings').select('nickname,score,risk,title,hidden').eq('user_id', user.id).maybeSingle();
    return { row: data || null, error };
  }

  // 내 최고 기록이 랭킹의 점수보다 높을 때만 올린다
  async function sync() {
    const { db, user } = Meta.session();
    if (!db || !user) return;
    const { row, error } = await fetchMine();
    if (error || !row) return;
    const best = Meta.bestRun();
    if (!best || (row.score !== null && best.score <= row.score)) return;
    const res = await db.from('rankings').update({ ...best, updated_at: new Date().toISOString() }).eq('user_id', user.id);
    if (res.error) toast('랭킹 등록 실패');
  }

  // 첫 로그인 때 한 번만 만든다. 변경과 삭제는 DB에서도 막혀 있다
  async function createNick(value) {
    const { db, user } = Meta.session();
    const nickname = value.trim();
    if (!db || !user || busyNow) return;
    if (!NICK.test(nickname)) return toast('닉네임은 한글·영문·숫자·_ 2~12자입니다.');
    if (!confirm(`닉네임 "${nickname}"(으)로 정할까요?\n한 번 정하면 바꿀 수 없습니다.`)) return;
    busyNow = true;
    try {
      const { error } = await db.from('rankings').insert({ user_id: user.id, nickname });
      if (error) {
        if (error.code !== '23505') return toast('닉네임 저장 실패');
        // 다른 탭에서 이미 만든 경우와 이름 중복을 구분
        const again = await fetchMine();
        if (!again.row) return toast('이미 사용 중인 닉네임입니다.');
      }
      closeGate(); await sync(); toast('닉네임이 등록됐습니다.');
      if (!$r('ranking').classList.contains('hidden')) await render();
    } finally { busyNow = false; }
  }

  // 생성 창이 화면 하단 안내를 가리므로 여기에도 링크를 둔다
  function contactLinks() {
    const p = el('p', '', 'text-[11px] text-slate-500 mt-3');
    const link = (text, href) => { const a = el('a', text, 'underline'); a.href = href; a.target = '_blank'; a.rel = 'noopener noreferrer'; return a; };
    p.append(link('개인정보 처리 안내', 'privacy.html'), ' · 문의·삭제 요청: ', link('인스타그램 @_cyan09', 'https://www.instagram.com/_cyan09/'));
    return p;
  }

  function closeGate() { $r('nickgate').classList.add('hidden'); }

  // 로그인했는데 닉네임이 없으면 생성 창을 띄운다
  async function ensureNick() {
    const { user } = Meta.session();
    if (!user) return closeGate();
    const { row, error } = await fetchMine();
    if (error) return toast('닉네임 정보를 불러오지 못했습니다.');
    if (Meta.session().user?.id !== user.id) return;
    if (row) { closeGate(); return sync(); }
    const input = el('input', undefined, 'w-full bg-slate-950 border border-slate-600 rounded px-3 py-3 text-base my-3');
    input.id = 'nick'; input.maxLength = 12; input.placeholder = '한글·영문·숫자·_ 2~12자';
    $r('nickBody').replaceChildren(
      el('h2', '🪪 야수 닉네임 만들기', 'text-xl font-black mb-2'),
      el('p', '⚠️ 닉네임은 한 번 정하면 바꿀 수 없습니다.', 'text-sm font-bold text-rose-400'),
      el('p', '랭킹에 닉네임과 최고 기록이 모두에게 공개됩니다. 실명 등 개인정보는 쓰지 마세요. 랭킹 숨기기는 나중에 할 수 있습니다.', 'text-xs text-slate-400 mt-1'),
      input,
      button('이 닉네임으로 시작', () => createNick(input.value), 'on w-full'),
      button('만들지 않고 로그아웃', () => Meta.toggleAuth(), 'w-full mt-2'),
      contactLinks());
    $r('nickgate').classList.remove('hidden');
  }

  async function setHidden(hidden) {
    const { db, user } = Meta.session();
    if (!db || !user) return;
    const { error } = await db.from('rankings').update({ hidden }).eq('user_id', user.id);
    if (error) return toast('설정 저장 실패');
    toast(hidden ? '랭킹에서 숨겼습니다.' : '랭킹에 다시 표시합니다.'); await render();
  }

  async function render() {
    const body = $r('rankBody');
    const { db, user } = Meta.session();
    const close = button('닫기', () => $r('ranking').classList.add('hidden'), 'w-full mt-3');
    const head = el('h2', '🏆 야수 랭킹', 'text-xl font-black mb-1');
    const note = el('p', '알바비를 뺀 투자 성과 기준 · 계정별 최고 기록 · 상위 50명', 'text-xs text-slate-400 mb-3');
    if (!db) return body.replaceChildren(head, el('p', '랭킹은 아직 준비 중입니다.'), close);
    body.replaceChildren(head, note, el('p', '불러오는 중...'), close);

    const [top, me] = await Promise.all([
      db.from('rankings').select('user_id,nickname,score,risk,title').not('score', 'is', null).eq('hidden', false)
        .order('score', { ascending: false }).order('updated_at', { ascending: true }).limit(50),
      fetchMine()
    ]);
    if (top.error || me.error) return body.replaceChildren(head, el('p', '랭킹을 불러오지 못했습니다. 잠시 후 다시 시도하세요.'), close);
    mine = me.row;

    const box = el('div', undefined, 'bg-slate-900 rounded p-2 mb-3');
    if (!user) box.append(el('p', '구글 로그인 후 닉네임을 만들면 랭킹에 참여할 수 있습니다.', 'text-sm'));
    else if (!mine) box.append(button('닉네임 만들기', ensureNick, 'on w-full'));
    else {
      box.append(el('p', `🪪 ${mine.nickname} (변경 불가)`, 'font-bold text-sm'));
      let status = '아직 등록된 기록이 없습니다. 한 판을 끝내면 올라갑니다.';
      if (mine.hidden) status = '랭킹에서 숨긴 상태입니다.';
      else if (mine.score !== null) {
        const above = await db.from('rankings').select('user_id', { count: 'exact', head: true }).gt('score', mine.score).eq('hidden', false);
        status = `${above.error ? '' : `내 순위 ${above.count + 1}위 · `}$${Number(mine.score).toLocaleString()}`;
      }
      box.append(el('p', status, 'text-sm text-amber-300 mt-2'),
        button(mine.hidden ? '랭킹에 다시 표시' : '랭킹에서 숨기기', () => setHidden(!mine.hidden), 'mt-2'));
    }

    const list = el('div', undefined, 'space-y-1');
    (top.data || []).forEach((r, i) => {
      const line = el('div', undefined, 'flex justify-between gap-2 rounded p-2 ' + (user && r.user_id === user.id ? 'bg-amber-900/60' : 'bg-slate-900'));
      const who = el('div', undefined, 'min-w-0');
      who.append(el('p', `${['🥇', '🥈', '🥉'][i] || i + 1 + '위'} ${r.nickname}`, 'font-bold text-sm'),
        el('p', r.title || '', 'text-[11px] text-slate-400'));
      const num = el('div', undefined, 'text-right num shrink-0');
      num.append(el('p', '$' + Number(r.score).toLocaleString(), 'text-sm font-bold'),
        el('p', `위험관리 ${Number(r.risk)}점`, 'text-[11px] text-slate-400'));
      line.append(who, num); list.append(line);
    });
    if (!list.children.length) list.append(el('p', '아직 기록이 없습니다. 1등 자리가 비어 있어요.', 'text-sm'));
    body.replaceChildren(head, note, box, list, close);
  }

  async function open() {
    $r('ranking').classList.remove('hidden');
    await sync(); await render();
  }
  return { open, sync, createNick, ensureNick, closeGate };
})();
