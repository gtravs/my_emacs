// The browser's file picker does not expose a local path. Ask Emacs to select it.
document.addEventListener('click', async event => {
  const button = event.target.closest && event.target.closest('[data-open-local], #hero-open');
  if (!button) return;
  event.preventDefault(); event.stopImmediatePropagation();
  const token = location.pathname.split('/').pop();
  try {
    const response = await fetch('/_office-choose/' + token, {method: 'POST'});
    if (!response.ok) throw new Error(await response.text());
  } catch (error) { window.alert(error.message || '无法打开文件选择器，请使用 C-c x。'); }
}, true);
