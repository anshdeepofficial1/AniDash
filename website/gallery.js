(() => {
  const filters = document.querySelector('.shot-filters');
  const dialog = document.getElementById('shot-dialog');
  if (!filters || !dialog) return;
  const sections = [...document.querySelectorAll('.shot-section')];
  const links = [...document.querySelectorAll('.shot-link')];
  const count = document.querySelector('.shot-count');
  const image = document.getElementById('shot-dialog-img');
  const title = document.getElementById('shot-dialog-title');
  const detail = document.getElementById('shot-dialog-description');
  const position = document.getElementById('shot-dialog-count');
  const original = document.getElementById('shot-original');
  const prev = document.getElementById('shot-prev');
  const next = document.getElementById('shot-next');
  const close = document.getElementById('shot-close');
  let visible = links;
  let active = -1;
  let returnFocus;
  filters.hidden = false;
  const buttons = [...filters.querySelectorAll('[data-filter]')];
  const filterNames = new Set(buttons.map(item => item.dataset.filter));
  function filterGallery(filter) {
    if (!filterNames.has(filter)) filter = 'all';
    buttons.forEach(item => item.setAttribute('aria-pressed', String(item.dataset.filter === filter)));
    sections.forEach(section => {
      const category = section.dataset.category;
      section.hidden = filter !== 'all' && category !== filter && !(filter === 'android' && category !== 'go');
    });
    visible = links.filter(link => !link.closest('.shot-section').hidden);
    count.textContent = visible.length + (visible.length === 1 ? ' screenshot' : ' screenshots');
  }
  function applyHash() {
    if (dialog.open) dialog.close();
    filterGallery(location.hash.slice(1));
  }
  filters.addEventListener('click', event => {
    const button = event.target.closest('[data-filter]');
    if (!button) return;
    const filter = button.dataset.filter;
    filterGallery(filter);
    const url = new URL(location.href);
    url.hash = filter === 'all' ? '' : filter;
    history.replaceState(null, '', url);
  });
  window.addEventListener('hashchange', applyHash);
  applyHash();
  function render(index) {
    if (index < 0 || index >= visible.length) return;
    active = index;
    const link = visible[index];
    const photo = link.querySelector('img');
    image.src = link.href;
    image.alt = photo.alt;
    dialog.scrollTop = 0;
    title.textContent = link.dataset.title;
    detail.textContent = link.dataset.description;
    position.textContent = (index + 1) + ' of ' + visible.length;
    original.href = link.href;
    prev.disabled = index === 0;
    next.disabled = index === visible.length - 1;
  }
  links.forEach(link => link.addEventListener('click', event => {
    if (typeof dialog.showModal !== 'function' || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    returnFocus = link;
    render(visible.indexOf(link));
    dialog.showModal();
    close.focus();
  }));
  close.addEventListener('click', () => dialog.close());
  prev.addEventListener('click', () => render(active - 1));
  next.addEventListener('click', () => render(active + 1));
  dialog.addEventListener('keydown', event => {
    if (event.key === 'ArrowLeft') { event.preventDefault(); render(active - 1); }
    if (event.key === 'ArrowRight') { event.preventDefault(); render(active + 1); }
  });
  dialog.addEventListener('click', event => {
    if (event.target !== dialog) return;
    const r = dialog.getBoundingClientRect();
    if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) dialog.close();
  });
  dialog.addEventListener('close', () => {
    image.removeAttribute('src');
    returnFocus?.focus();
  });
})();
