(() => {
  const copyBtn = document.getElementById('copy-cmd-btn');
  const cmdText = document.getElementById('quarantine-cmd');
  if (copyBtn && cmdText) {
    copyBtn.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(cmdText.textContent);
        copyBtn.textContent = '已复制';
        setTimeout(() => { copyBtn.textContent = '复制命令'; }, 1800);
      } catch {
        copyBtn.textContent = '请手动复制';
      }
    });
  }
})();
