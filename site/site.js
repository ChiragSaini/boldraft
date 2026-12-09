document.documentElement.classList.add('m-enter');

const historyExample = document.querySelector('[data-moment="word-highlight"]');
if (historyExample && 'IntersectionObserver' in window) {
  const observer = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return;
    historyExample.classList.add('moment-visible');
    observer.disconnect();
  }, { threshold: 0.45 });
  historyExample.dataset.momentMounted = 'true';
  observer.observe(historyExample);
}

for (const button of document.querySelectorAll('[data-copy]')) {
  const source = document.getElementById(button.dataset.copy);
  const status = button.closest('.terminal, .history-window').querySelector('[role="status"]');
  button.hidden = false;

  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(source.textContent.trim());
      status.textContent = 'Copied to clipboard.';
    } catch {
      const range = document.createRange();
      range.selectNodeContents(source);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      status.textContent = 'Text selected. Use your copy shortcut.';
    }
  });
}
