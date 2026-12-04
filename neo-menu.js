// neo-menu.js
// MapOn 管理画面(neo.html)のスマホ表示:右上の横3本線を押すと、右からメニュー(サイドバーのよう)が出る。
// ・メニューを閉じる方法:× / 外側の暗い部分 / Esc / 項目を押す / 画面の移動(アドレスの # が変わる) / 画面幅がPCの大きさになる
// ・開いている間は、後ろの画面をスクロールさせない。Tab キーは、メニューの中だけで回る。閉じたら、横3本線にフォーカスを戻す。
// PC(768pxより広い)では、ボタンは出ず、これまでどおり左のサイドバー。

const MOBILE = '(max-width: 768px)';

export function installMenu() {
    const btn = document.getElementById('menuBtn');
    const menu = document.getElementById('navMenu');
    const backdrop = document.getElementById('menuBackdrop');
    const closeBtn = document.getElementById('menuClose');
    if (!btn || !menu || !backdrop || window.__menuInstalled) return;
    window.__menuInstalled = true;

    const mq = window.matchMedia(MOBILE);
    const isOpen = () => menu.classList.contains('open');
    const items = () => [...menu.querySelectorAll('a[href], button')].filter((n) => !n.disabled && n.offsetParent !== null);

    function setOpen(open, { focusBack = true } = {}) {
        if (open && !mq.matches) return;
        menu.classList.toggle('open', open);
        backdrop.classList.toggle('open', open);
        btn.setAttribute('aria-expanded', String(open));
        btn.setAttribute('aria-label', open ? 'メニューを閉じる' : 'メニューを開く');
        document.documentElement.classList.toggle('menu-open', open);
        if (open) {
            const first = menu.querySelector('.nav-item.active') || menu.querySelector('.nav-item');
            if (first) first.focus({ preventScroll: true });
        } else if (focusBack && mq.matches) {
            btn.focus({ preventScroll: true });
        }
    }

    btn.addEventListener('click', () => setOpen(!isOpen()));
    closeBtn?.addEventListener('click', () => setOpen(false));
    backdrop.addEventListener('click', () => setOpen(false, { focusBack: false }));
    // 項目を押したら閉じる(移動・ログアウト・「使えません」の案内のどれでも)
    menu.addEventListener('click', (e) => { if (e.target.closest('a.nav-item')) setOpen(false, { focusBack: false }); });
    window.addEventListener('hashchange', () => { if (isOpen()) setOpen(false, { focusBack: false }); });
    const onWide = () => { if (!mq.matches && isOpen()) setOpen(false, { focusBack: false }); };
    if (mq.addEventListener) mq.addEventListener('change', onWide); else if (mq.addListener) mq.addListener(onWide);

    document.addEventListener('keydown', (e) => {
        if (!isOpen()) return;
        if (e.key === 'Escape') { e.preventDefault(); setOpen(false); return; }
        if (e.key !== 'Tab') return;
        const list = items();
        if (!list.length) return;
        const first = list[0], last = list[list.length - 1];
        if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
        else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
        else if (!menu.contains(document.activeElement)) { e.preventDefault(); first.focus(); }
    });
}
