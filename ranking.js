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
    const { data, error } = await db.from('rankings').select('nickname,score,risk,title').eq('user_id', user.id).maybeSingle();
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

  async function saveNick(value) {
    const { db, user } = Meta.session();
    const nickname = value.trim();
    if (!db || !user || busyNow) return;
    if (!NICK.test(nickname)) return toast('닉네임은 한글·영문·숫자·_ 2~12자입니다.');
    busyNow = true;
    try {
      const current = await fetchMine();
      if (current.error) return toast('랭킹 서버에 연결하지 못했습니다.');
      const stamp = { nickname, updated_at: new Date().toISOString() };
      const { error } = current.row
        ? await db.from('rankings').update(stamp).eq('user_id', user.id)
        : await db.from('rankings').insert({ user_id: user.id, ...stamp });
      if (error) return toast(error.code === '23505' ? '이미 사용 중인 닉네임입니다.' : '닉네임 저장 실패');
      await sync(); toast('닉네임을 저장했습니다.'); await render();
    } finally { busyNow = false; }
  }

  async function remove() {
    const { db, user } = Meta.session();
    if (!db || !user || !confirm('랭킹에서 내 닉네임과 기록을 삭제할까요?')) return;
    const { error } = await db.from('rankings').delete().eq('user_id', user.id);
    if (error) return toast('삭제 실패');
    mine = null; toast('랭킹에서 삭제했습니다.'); await render();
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
      db.from('rankings').select('user_id,nickname,score,risk,title').not('score', 'is', null)
        .order('score', { ascending: false }).order('updated_at', { ascending: true }).limit(50),
      fetchMine()
    ]);
    if (top.error || me.error) return body.replaceChildren(head, el('p', '랭킹을 불러오지 못했습니다. 잠시 후 다시 시도하세요.'), close);
    mine = me.row;

    const box = el('div', undefined, 'bg-slate-900 rounded p-2 mb-3');
    if (!user) box.append(el('p', '구글 로그인 후 닉네임을 정하면 랭킹에 참여할 수 있습니다.', 'text-sm'));
    else {
      const input = el('input', undefined, 'flex-1 min-w-0 bg-slate-950 border border-slate-600 rounded px-2 py-2 text-base');
      input.id = 'nick'; input.maxLength = 12; input.placeholder = '닉네임 2~12자'; input.value = mine?.nickname || '';
      const row = el('div', undefined, 'flex gap-2');
      row.append(input, button(mine ? '닉네임 변경' : '닉네임 등록', () => saveNick(input.value), 'on'));
      box.append(row, el('p', '닉네임과 최고 기록은 모두에게 공개됩니다. 실명 등 개인정보는 쓰지 마세요.', 'text-[11px] text-slate-500 mt-1'));
      if (mine) {
        let status = '아직 등록된 기록이 없습니다. 한 판을 끝내면 올라갑니다.';
        if (mine.score !== null) {
          const above = await db.from('rankings').select('user_id', { count: 'exact', head: true }).gt('score', mine.score);
          status = `${above.error ? '' : `내 순위 ${above.count + 1}위 · `}$${Number(mine.score).toLocaleString()}`;
        }
        box.append(el('p', status, 'text-sm text-amber-300 mt-2'), button('랭킹에서 삭제', remove, 'mt-2'));
      }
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
  return { open, sync, saveNick };
})();
