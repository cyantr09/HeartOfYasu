// 꾼들의 전쟁: 상대 패만 보이는 심리전. 가상 칩 전용이며 본편 자산과 무관하다.
const War = (() => {
  const BOSSES = [
    { name: '🐣 팔랑귀 최씨', bluff: .05, nerve: .2, tell: '정직한 편. 크게 걸면 대개 이유가 있다.' },
    { name: '🦊 구라왕 장타짜', bluff: .35, nerve: .45, tell: '입만 열면 뻥. 큰 베팅을 다 믿지 말 것.' },
    { name: '🐍 설계자 마담 흑장미', bluff: .18, nerve: .35, tell: '좀처럼 속을 드러내지 않는다.' }
  ];
  const ANTE = 50, START = 1000;
  let G;
  const $w = id => document.getElementById(id);
  const rnd = () => Math.random();

  function open() {
    $w('titles').classList.add('hidden');
    G = { boss: 0, me: START, foe: START, deck: [], msg: '', hand: 0 };
    $w('war').classList.remove('hidden'); deal();
  }
  function close() { $w('war').classList.add('hidden'); }
  // 상대 패(내 패를 보고 판단)를 기준으로 한 승률 근사
  const strength = card => (card - 1) / 9;

  function deal() {
    if (G.deck.length < 2) {
      G.deck = [...Array(20)].map((_, i) => i % 10 + 1);
      for (let i = G.deck.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [G.deck[i], G.deck[j]] = [G.deck[j], G.deck[i]]; }
      G.shuffled = true;
    } else G.shuffled = false;
    G.mine = G.deck.pop(); G.theirs = G.deck.pop();
    G.hand++; G.ante = ANTE + Math.floor((G.hand - 1) / 3) * 10; // 3판마다 참가비 인상
    const ante = Math.min(G.ante, G.me, G.foe);
    G.me -= ante; G.foe -= ante; G.pot = ante * 2;
    // 상대는 자기 패를 모르고 내 패만 본다: 내 패가 낮을수록 세게 거는 경향.
    // 판단에 잡음을 섞고, 허세(세게)와 함정(안 걸기)도 쓴다.
    const b = BOSSES[G.boss], read = 1 - strength(G.mine) + (rnd() - .5) * 1.4;
    let size = read > .7 ? 200 : read > .4 ? 100 : 0;
    if (rnd() < b.bluff) size = rnd() < .6 ? 200 : 0;
    G.foeBet = Math.min(size, G.foe, G.me);
    G.foe -= G.foeBet; G.pot += G.foeBet;
    G.done = false; render();
  }

  function showdown() {
    if (G.mine > G.theirs) { G.me += G.pot; return `승리! +${G.pot}칩`; }
    if (G.mine < G.theirs) { G.foe += G.pot; return '패배...'; }
    G.me += G.pot / 2; G.foe += G.pot / 2; return '무승부, 판돈 반환';
  }
  function act(kind) {
    if (G.done) return;
    let result;
    if (kind === 'fold') { G.foe += G.pot; result = '다이. 몸을 사렸습니다.'; }
    else {
      const call = Math.min(G.foeBet, G.me);
      G.me -= call; G.pot += call;
      const raise = kind === 'raise' ? Math.min(200, G.me, G.foe) : 0;
      if (raise > 0) {
        G.me -= raise; G.pot += raise;
        // 상대는 내 패를 보고 받을지 결정
        if (rnd() < 1 - strength(G.mine) * .9 || rnd() < BOSSES[G.boss].nerve * .4) {
          G.foe -= raise; G.pot += raise; result = '상대가 받았다! ' + showdown();
        } else { result = `상대 다이! +${G.pot}칩`; G.me += G.pot; }
      } else result = showdown();
    }
    G.msg = `내 패 ${G.mine} vs 상대 패 ${G.theirs} · ${result}`;
    G.done = true; render();
  }
  function nextBoss() { G.boss++; G.foe = START; G.me += 300; G.deck = []; G.msg = ''; G.hand = 0; deal(); }

  function render() {
    const b = BOSSES[G.boss];
    let actions;
    if (!G.done) actions = `<div class="grid grid-cols-3 gap-2">
      <button class="btn" onclick="War.act('fold')">🏳️ 다이</button>
      <button class="btn bg-sky-700" onclick="War.act('call')">콜 ${Math.min(G.foeBet, G.me)}</button>
      <button class="btn bg-rose-700" onclick="War.act('raise')" ${G.me > G.foeBet && G.foe > 0 ? '' : 'disabled'}>🔥 레이즈</button></div>`;
    else if (G.me <= 0) actions = '<p class="font-black text-rose-400 mb-2">💸 올인 패배. 칩이 전부 털렸습니다.</p><button class="btn on w-full" onclick="War.open()">처음부터</button>';
    else if (G.foe <= 0 && G.boss < BOSSES.length - 1) actions = '<button class="btn on w-full" onclick="War.nextBoss()">다음 꾼 상대하기 (+300칩)</button>';
    else if (G.foe <= 0) actions = '<p class="font-black text-amber-400 mb-2">👑 전쟁 제패! 이 판의 꾼은 당신입니다.</p>';
    else actions = '<button class="btn on w-full" onclick="War.deal()">다음 패</button>';
    if (G.done && G.foe <= 0 && G.boss === BOSSES.length - 1 && !G.recorded) { G.recorded = true; Meta.warWin(); }
    const card = v => `<div class="text-4xl font-black num bg-slate-950 border border-slate-600 rounded-lg py-6">${v}</div>`;
    $w('warBody').innerHTML = `<h2 class="text-xl font-black">🃏 꾼들의 전쟁 <span class="text-xs text-slate-400">${G.boss + 1}/3</span></h2>
      <p class="text-xs text-slate-400 mb-3">패는 1~10 두 장씩. 높은 숫자가 승리. <b>상대 패만 보입니다.</b> 상대는 당신 패를 보고 베팅하지만 가끔 허세를 부립니다. 20장을 다 쓰면 다시 섞으니 나온 카드를 기억하세요. 가상 칩 전용.</p>
      <p class="font-bold">${b.name}</p><p class="text-xs italic text-slate-400 mb-2">${b.tell}</p>
      <div class="grid grid-cols-2 gap-3 text-center mb-3"><div><p class="text-xs">상대 이마의 패 · 칩 ${G.foe}</p>${card(G.theirs)}</div><div><p class="text-xs">내 패 · 칩 ${G.me}</p>${card(G.done ? G.mine : '?')}</div></div>
      <p class="num text-sm mb-2">판돈 ${G.pot} · 상대 추가 베팅 ${G.foeBet}${G.shuffled ? ' · 🔀 새로 섞음' : ''}</p>
      ${G.done ? `<p class="text-amber-300 text-sm mb-2">${G.msg}</p>` : '<p class="text-[11px] text-slate-500 mb-2">참가비 ${G.ante}칩(3판마다 10칩 인상). 레이즈는 콜 후 최대 200칩 추가.</p>'}
      ${actions}<button class="btn w-full mt-2" onclick="War.close()">나가기</button>`;
  }
  return { open, close, deal, act, nextBoss, state: () => G };
})();
