(() => {
  const appsPage1 = [
    { name: 'Safari 浏览器', keys: ['safari', 'liulanqi', 'llq'], icon: '🧭', bg: 'linear-gradient(135deg,#38bdf8,#2563eb)' },
    { name: '微信', keys: ['weixin', 'wx', 'wechat'], icon: '💬', bg: 'linear-gradient(135deg,#4ade80,#16a34a)' },
    { name: '访达 Finder', keys: ['finder', 'fangda', 'fd'], icon: '😊', bg: 'linear-gradient(135deg,#60a5fa,#1d4ed8)' },
    { name: '邮件', keys: ['mail', 'youjian', 'yj'], icon: '✉️', bg: 'linear-gradient(135deg,#38bdf8,#0284c7)' },
    { name: '备忘录', keys: ['notes', 'beiwanglu', 'bwl'], icon: '📝', bg: 'linear-gradient(135deg,#fde047,#eab308)' },
    { name: '日历', keys: ['calendar', 'rili', 'rl'], icon: '📅', bg: 'linear-gradient(135deg,#f87171,#dc2626)' },
    { name: '信息', keys: ['messages', 'xinxi', 'xx'], icon: '💭', bg: 'linear-gradient(135deg,#34d399,#059669)' },
    { name: '照片', keys: ['photos', 'zhaopian', 'zp'], icon: '🌸', bg: 'linear-gradient(135deg,#fb923c,#ec4899)' },
    { name: '音乐', keys: ['music', 'yinyue', 'yy'], icon: '🎵', bg: 'linear-gradient(135deg,#fb7185,#e11d48)' },
    { name: 'App Store', keys: ['appstore', 'shangdian', 'sd'], icon: '🅰️', bg: 'linear-gradient(135deg,#3b82f6,#1d4ed8)' },
    { name: '系统设置', keys: ['settings', 'shezhi', 'sz'], icon: '⚙️', bg: 'linear-gradient(135deg,#94a3b8,#475569)' },
    {
      name: '实用工具',
      isFolder: true,
      keys: ['utilities', 'shiyonggongju', 'sygj'],
      items: [
        { name: '终端', keys: ['terminal', 'zhongduan', 'zd'], icon: '⌨️', bg: 'linear-gradient(135deg,#334155,#0f172a)' },
        { name: '活动监视器', keys: ['activity', 'huodongjianshiqi', 'hdjsq'], icon: '📈', bg: 'linear-gradient(135deg,#22c55e,#15803d)' },
        { name: '磁盘工具', keys: ['disk', 'cipangongju', 'cpgj'], icon: '💽', bg: 'linear-gradient(135deg,#64748b,#334155)' },
        { name: '截屏', keys: ['screenshot', 'jieping', 'jp'], icon: '✂️', bg: 'linear-gradient(135deg,#a855f7,#7e22ce)' },
        { name: '控制台', keys: ['console', 'kongzhitai', 'kzt'], icon: '🖥️', bg: 'linear-gradient(135deg,#f59e0b,#b45309)' },
        { name: '系统信息', keys: ['sysinfo', 'xitongxinxi', 'xtxx'], icon: 'ℹ️', bg: 'linear-gradient(135deg,#3b82f6,#1e40af)' }
      ]
    }
  ];

  const appsPage2 = [
    { name: 'Xcode', keys: ['xcode', 'kaifa'], icon: '🔨', bg: 'linear-gradient(135deg,#38bdf8,#0284c7)' },
    { name: 'VS Code', keys: ['vscode', 'code'], icon: '💠', bg: 'linear-gradient(135deg,#22d3ee,#0284c7)' },
    { name: '播客', keys: ['podcasts', 'boke', 'bk'], icon: '🎙️', bg: 'linear-gradient(135deg,#c084fc,#9333ea)' },
    { name: '天气', keys: ['weather', 'tianqi', 'tq'], icon: '⛅', bg: 'linear-gradient(135deg,#60a5fa,#2563eb)' },
    { name: '时钟', keys: ['clock', 'shizhong', 'sz'], icon: '⏰', bg: 'linear-gradient(135deg,#1e293b,#090d16)' },
    { name: '提醒事项', keys: ['reminders', 'tixingshixiang', 'txsx'], icon: '✅', bg: 'linear-gradient(135deg,#fb923c,#ea580c)' }
  ];

  const gridEl = document.getElementById('lp-grid');
  const searchEl = document.getElementById('lp-search');
  const clearEl = document.getElementById('lp-clear');
  const dotsEl = document.getElementById('lp-dots');
  const folderModal = document.getElementById('lp-folder-modal');
  const folderGrid = document.getElementById('lp-folder-grid');
  const folderBackdrop = folderModal.querySelector('.lp-folder-backdrop');

  let currentPage = 0;

  function renderIconNode(item) {
    const el = document.createElement('div');
    el.className = 'lp-item';

    if (item.isFolder) {
      const thumb = document.createElement('div');
      thumb.className = 'lp-folder-thumb';
      item.items.slice(0, 9).forEach((sub) => {
        const dot = document.createElement('div');
        dot.className = 'lp-mini-dot';
        dot.style.background = sub.bg;
        thumb.appendChild(dot);
      });
      el.appendChild(thumb);
      el.addEventListener('click', () => openFolder(item));
    } else {
      const icon = document.createElement('div');
      icon.className = 'lp-icon';
      icon.style.background = item.bg;
      icon.textContent = item.icon;
      el.appendChild(icon);
    }

    const label = document.createElement('span');
    label.className = 'lp-label';
    label.textContent = item.name;
    el.appendChild(label);
    return el;
  }

  function openFolder(folder) {
    folderGrid.innerHTML = '';
    folder.items.forEach((sub) => folderGrid.appendChild(renderIconNode(sub)));
    folderModal.hidden = false;
  }

  folderBackdrop.addEventListener('click', () => {
    folderModal.hidden = true;
  });

  function render() {
    const q = searchEl.value.trim().toLowerCase();
    clearEl.hidden = q.length === 0;
    gridEl.innerHTML = '';

    if (q) {
      dotsEl.style.visibility = 'hidden';
      const all = [];
      appsPage1.forEach((item) => {
        if (item.isFolder) all.push(...item.items);
        else all.push(item);
      });
      all.push(...appsPage2);

      const matched = all.filter((item) => {
        if (item.name.toLowerCase().includes(q)) return true;
        return item.keys.some((k) => k.includes(q));
      });

      if (matched.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'lp-empty';
        empty.textContent = `未找到匹配 "${searchEl.value}" 的应用`;
        gridEl.appendChild(empty);
      } else {
        matched.forEach((item) => gridEl.appendChild(renderIconNode(item)));
      }
      return;
    }

    dotsEl.style.visibility = 'visible';
    const list = currentPage === 0 ? appsPage1 : appsPage2;
    list.forEach((item) => gridEl.appendChild(renderIconNode(item)));

    dotsEl.querySelectorAll('.lp-dot').forEach((dot) => {
      dot.classList.toggle('active', Number(dot.dataset.page) === currentPage);
    });
  }

  searchEl.addEventListener('input', render);
  clearEl.addEventListener('click', () => {
    searchEl.value = '';
    searchEl.focus();
    render();
  });

  dotsEl.querySelectorAll('.lp-dot').forEach((dot) => {
    dot.addEventListener('click', () => {
      currentPage = Number(dot.dataset.page);
      render();
    });
  });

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

  render();
})();
