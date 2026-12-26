// Menu button on narrow screens, copy buttons and the gallery's choosers. The
// pages work without this file: the menu is a list of links and every format shows.
// Menu and copy buttons adapted from Docs/Site/site.js of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
document.documentElement.classList.add('js');
document.addEventListener('DOMContentLoaded', () => {
  const toggle = document.querySelector('.nav-toggle');
  const nav = document.getElementById('site-nav');
  if (toggle && nav) {
    const close = () => { nav.classList.remove('open'); toggle.setAttribute('aria-expanded', 'false'); };
    toggle.addEventListener('click', () => {
      const open = nav.classList.toggle('open');
      toggle.setAttribute('aria-expanded', String(open));
      if (open) nav.querySelector('a')?.focus();
    });
    nav.addEventListener('click', event => { if (event.target.closest('a')) close(); });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape' && nav.classList.contains('open')) { close(); toggle.focus(); }
    });
  }
  for (const button of document.querySelectorAll('button.copy')) {
    button.addEventListener('click', async () => {
      const source = document.getElementById(button.dataset.copy);
      try {
        await navigator.clipboard.writeText(source.innerText);
        button.textContent = 'Copied';
      } catch {
        button.textContent = 'Select and copy';
      }
      setTimeout(() => { button.textContent = 'Copy'; }, 1800);
    });
  }
  for (const chooser of document.querySelectorAll('.chooser')) {
    const views = [...chooser.closest('section').querySelectorAll('.view')];
    const update = () => {
      const chosen = chooser.querySelector('input:checked').value;
      for (const view of views) view.hidden = view.dataset.view !== chosen;
    };
    chooser.hidden = false;
    chooser.addEventListener('change', update);
    update();
  }
});
