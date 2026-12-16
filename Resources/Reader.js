(() => {
  if (!window.__readerPosStack) {
    window.__readerPosStack = [];
  }
  window.__readerPushPos = () => {
    const max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
    const ratio = max > 0 ? (window.scrollY / max) : 0;
    window.__readerPosStack.push(ratio);
    return window.__readerPosStack.length;
  };
  window.__readerGoBackPos = () => {
    if (!window.__readerPosStack.length) return 0;
    const ratio = window.__readerPosStack.pop();
    window.__readerSeek(ratio);
    return window.__readerPosStack.length;
  };
  const postReaderMessage = (payload) => {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.readerNav) {
      window.webkit.messageHandlers.readerNav.postMessage(payload);
    }
  };
  // Probe rendered characters so paragraph margins and wrapped lines
  // are measured by WebKit, without walking the entire book.
  const readerLine = (start, step, accept) => {
    for (let y = start; y >= 0 && y < innerHeight; y += step) {
      for (const x of [innerWidth / 2, 4, innerWidth - 4]) {
        const caret = document.caretRangeFromPoint(x, y);
        if (!caret || caret.startContainer.nodeType !== Node.TEXT_NODE) continue;
        const node = caret.startContainer;
        const i = Math.min(caret.startOffset, node.length - 1);
        if (i < 0) continue;
        const range = document.createRange();
        range.setStart(node, i);
        range.setEnd(node, i + 1);
        const rect = range.getBoundingClientRect();
        if (rect.height && rect.top <= y && y < rect.bottom && accept(rect)) return rect;
      }
    }
    return null;
  };
  const scrollToReaderLine = (target) => {
    const tail = parseFloat(document.body.style.getPropertyValue('--reader-tail')) || 0;
    const end = document.documentElement.scrollHeight - tail;
    const extra = Math.max(0, target + innerHeight - end);
    document.body.style.setProperty('--reader-tail', extra + 'px');
    window.scrollTo(0, Math.max(0, target));
  };
  const alignReaderTop = () => {
    if (scrollY <= 0) return;
    const line = readerLine(0, 1, r => r.bottom > 0);
    if (line && line.top < 0) scrollToReaderLine(Math.floor(scrollY + line.top) - 1);
  };
  window.__readerPage = (direction) => {
    const current = scrollY;
    if (direction > 0) {
      if (current + innerHeight >= document.documentElement.scrollHeight - 1) return current;
      const last = readerLine(innerHeight - 1, -4, r => r.bottom <= innerHeight && r.top > 2);
      const next = last || readerLine(0, 4, r => r.top > 2);
      scrollToReaderLine(current + (next ? Math.floor(next.top) - 1 : innerHeight));
    } else {
      const first = readerLine(0, 4, r => r.bottom > 0);
      const target = Math.max(0, Math.ceil(current + (first?.bottom || 0) - innerHeight));
      window.scrollTo(0, target);
      const line = readerLine(0, 4, r => r.top >= 0);
      scrollToReaderLine(target && line ? Math.floor(scrollY + line.top) - 1 : target);
    }
    return window.scrollY;
  };
  window.__readerAlignTop = alignReaderTop;
  window.__readerSeek = ratio => {
    const max = Math.max(0, document.documentElement.scrollHeight - innerHeight);
    window.scrollTo(0, Math.round(max * ratio));
    if (ratio >= 1 && max > 0) {
      const first = readerLine(0, 2, r => r.top >= 0);
      if (first && first.top > 1) scrollToReaderLine(scrollY + Math.floor(first.top) - 1);
    } else {
      alignReaderTop();
    }
  };
  window.__readerChapters = tokens => {
    const max = Math.max(1, document.documentElement.scrollHeight - innerHeight);
    return tokens.map(token => {
      const target = findTargetForFragment(token);
      return target ? Math.max(0, Math.floor(target.getBoundingClientRect().top + scrollY)) / max : -1;
    });
  };
  const normalizeAnchor = (raw) => {
    if (!raw) return '';
    let value = raw;
    try { value = decodeURIComponent(value); } catch (_) {}
    return value
      .replace(/[^A-Za-z0-9\-_:\.]+/g, '-')
      .replace(/-{2,}/g, '-')
      .replace(/^-+|-+$/g, '');
  };
  const jumpToHref = (href) => {
    if (!href) return false;
    const fragment = fragmentFromHref(href);
    if (!fragment) return false;
    const target = findTargetForFragment(fragment);
    if (!target) return false;
    target.scrollIntoView({ block: 'start', inline: 'nearest' });
    return true;
  };
  window.__readerJumpToHref = jumpToHref;
  const fragmentFromHref = (href) => {
    if (!href) return '';
    if (href.startsWith('#')) return href.slice(1);
    const hashIndex = href.indexOf('#');
    return hashIndex >= 0 ? href.slice(hashIndex + 1) : '';
  };
  const findTargetForFragment = (fragment) => {
    if (!fragment) return null;
    const candidates = Array.from(new Set([fragment, normalizeAnchor(fragment)]))
      .filter(Boolean);
    for (const key of candidates) {
      const byId = document.getElementById(key);
      if (byId) return byId;
      const byName = document.getElementsByName(key);
      if (byName && byName.length > 0) return byName[0];
    }
    return null;
  };
  const closeFootnotePopover = () => {
    const existing = document.getElementById('reader-footnote-popover');
    if (existing) existing.remove();
  };
  const footnoteContainerFor = (target) => {
    if (!target) return null;
    const container = target.closest('li, aside, section, p, div');
    return container || target;
  };
  const hasFootnoteHint = (el) => {
    if (!el) return false;
    const attrs = [
      el.getAttribute('role') || '',
      el.getAttribute('epub:type') || '',
      el.getAttribute('class') || '',
      el.getAttribute('id') || '',
      el.getAttribute('name') || ''
    ].join(' ').toLowerCase();
    return attrs.includes('footnote') || attrs.includes('endnote') || /\bfn(ref)?\b/.test(attrs) || /\bnote(ref)?\b/.test(attrs);
  };
  const isLikelyFootnoteLink = (anchor, target) => {
    const text = (anchor.textContent || '').replace(/\s+/g, '').trim();
    const markerLike = /^\[?[0-9０-９一二三四五六七八九十百千]+[\]\)]?$/.test(text)
      || /^\[?[ivxlcdm]+[\]\)]?$/i.test(text);
    if (markerLike) return true;
    return hasFootnoteHint(anchor) || hasFootnoteHint(target) || hasFootnoteHint(footnoteContainerFor(target));
  };
  const cleanedFootnoteText = (container, marker) => {
    const clone = container.cloneNode(true);
    clone.querySelectorAll('script, style, noscript').forEach(el => el.remove());
    clone.querySelectorAll('a[href^="#"]').forEach(el => {
      const text = (el.textContent || '').trim();
      if (/^(↩|戻る|back|return)$/i.test(text) || text.length <= 2) {
        el.remove();
      }
    });
    let text = (clone.textContent || '').replace(/\s+/g, ' ').trim();
    const rawMarker = (marker || '').replace(/[\[\]\(\)]/g, '').trim();
    if (rawMarker) {
      const escaped = rawMarker.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      text = text.replace(new RegExp(`^\\[?${escaped}\\]?\\s*`), '').trim();
    }
    return text;
  };
  const showFootnotePopover = (anchor, target) => {
    const container = footnoteContainerFor(target);
    if (!container) return false;
    const text = cleanedFootnoteText(container, anchor.textContent || '');
    if (!text) return false;
    closeFootnotePopover();
    const popover = document.createElement('div');
    popover.id = 'reader-footnote-popover';
    if ((getComputedStyle(document.body).color || '').includes('255')) {
      popover.classList.add('reader-dark');
    }
    popover.textContent = text;
    document.body.appendChild(popover);

    const anchorRect = anchor.getBoundingClientRect();
    const popRect = popover.getBoundingClientRect();
    const margin = 12;
    let left = Math.min(Math.max(margin, anchorRect.left), window.innerWidth - popRect.width - margin);
    let top = anchorRect.bottom + 8;
    if (top + popRect.height + margin > window.innerHeight) {
      top = Math.max(margin, anchorRect.top - popRect.height - 8);
    }
    popover.style.left = `${left}px`;
    popover.style.top = `${top}px`;
    return true;
  };
  window.__readerRestoreInitialPosition = (ratio, blockID, blockOffset) => {
    const targetRatio = Number.isFinite(ratio) ? Math.max(0, Math.min(1, ratio)) : 0;
    let attempts = 0;
    const restore = () => {
      if (blockID) {
        window.__readerResizeAnchor = {
          id: blockID,
          offset: Number.isFinite(blockOffset) ? blockOffset : 0
        };
        const ok = window.__readerRestoreResizeAnchor && window.__readerRestoreResizeAnchor();
        if (!ok) {
          const max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
          window.scrollTo(0, targetRatio * max);
        }
      } else {
        const max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
        window.scrollTo(0, targetRatio * max);
      }
      attempts += 1;
      if (attempts < 12) {
        requestAnimationFrame(restore);
      } else {
        alignReaderTop();
        window.__readerResizeAnchor = null;
      }
    };
    requestAnimationFrame(restore);
  };
  const clearSearchMarks = () => {
    const marks = Array.from(document.querySelectorAll('mark.reader-search-hit'));
    for (const mark of marks) {
      const text = document.createTextNode(mark.textContent || '');
      mark.replaceWith(text);
    }
    document.body.normalize();
  };
  window.__readerSearch = (rawQuery) => {
    clearSearchMarks();
    const query = (rawQuery || '').trim();
    if (!query) return [];
    const lowerQuery = query.toLowerCase();
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode(node) {
        const parent = node.parentElement;
        if (!parent) return NodeFilter.FILTER_REJECT;
        if (parent.closest('script, style, noscript')) return NodeFilter.FILTER_REJECT;
        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });

    const textNodes = [];
    let current;
    while ((current = walker.nextNode())) {
      textNodes.push(current);
    }

    const maxResults = 200;
    let matchIndex = 0;
    const results = [];
    for (const node of textNodes) {
      if (matchIndex >= maxResults) break;
      const source = node.nodeValue || '';
      const lower = source.toLowerCase();
      const hits = [];
      let cursor = 0;
      while (cursor < lower.length && matchIndex + hits.length < maxResults) {
        const at = lower.indexOf(lowerQuery, cursor);
        if (at < 0) break;
        hits.push(at);
        cursor = at + Math.max(1, query.length);
      }
      if (!hits.length) continue;

      const fragment = document.createDocumentFragment();
      let start = 0;
      for (const at of hits) {
        if (at > start) {
          fragment.appendChild(document.createTextNode(source.slice(start, at)));
        }
        const end = at + query.length;
        const mark = document.createElement('mark');
        mark.className = 'reader-search-hit';
        mark.id = `reader-search-hit-${matchIndex}`;
        mark.textContent = source.slice(at, end);
        fragment.appendChild(mark);

        const excerptStart = Math.max(0, at - 16);
        const excerptEnd = Math.min(source.length, end + 16);
        const excerpt = source.slice(excerptStart, excerptEnd).replace(/\s+/g, ' ').trim();
        results.push({
          id: `reader-search-${matchIndex}`,
          token: `reader-search-hit-${matchIndex}`,
          excerpt: excerpt || query,
          detail: `匹配 ${matchIndex + 1}`
        });

        matchIndex += 1;
        start = end;
        if (matchIndex >= maxResults) break;
      }
      if (start < source.length) {
        fragment.appendChild(document.createTextNode(source.slice(start)));
      }
      node.parentNode.replaceChild(fragment, node);
    }
    return results;
  };
  window.__readerJumpToSearchToken = (token) => {
    if (!token) return false;
    const all = document.querySelectorAll('mark.reader-search-hit.reader-search-active');
    all.forEach(el => el.classList.remove('reader-search-active'));
    const target = document.getElementById(token);
    if (!target) return false;
    target.classList.add('reader-search-active');
    target.scrollIntoView({ block: 'center', inline: 'nearest' });
    return true;
  };
  const readerBlocks = () => document.querySelectorAll('h1,h2,h3,h4,h5,h6,p,li,blockquote,pre,td,th');
  const ensureReaderBlockIDs = () => {
    let idx = 0;
    readerBlocks().forEach((el) => {
      if (!el.getAttribute('data-reader-block-id')) {
        el.setAttribute('data-reader-block-id', `rb-${idx}`);
      }
      idx += 1;
    });
  };
  const findTopVisibleBlock = () => {
    const topY = 8;
    for (const el of readerBlocks()) {
      const rect = el.getBoundingClientRect();
      if (rect.height <= 0) continue;
      if (rect.bottom <= topY) continue;
      return el;
    }
    return null;
  };
  const currentReaderAnchor = () => {
    ensureReaderBlockIDs();
    const top = findTopVisibleBlock();
    if (!top) return null;
    const rect = top.getBoundingClientRect();
    return {
      id: top.getAttribute('data-reader-block-id'),
      offset: 8 - rect.top
    };
  };
  window.__readerResizeAnchor = null;
  window.__readerResizeRatioStart = null;
  window.__readerCaptureResizeAnchor = () => {
    const anchor = currentReaderAnchor();
    if (!anchor) return false;
    window.__readerResizeAnchor = anchor;
    return true;
  };
  window.__readerRestoreResizeAnchor = () => {
    const anchor = window.__readerResizeAnchor;
    if (!anchor || !anchor.id) return false;
    const target = document.querySelector(`[data-reader-block-id="${anchor.id}"]`);
    if (!target) return false;
    const rect = target.getBoundingClientRect();
    const desiredTop = 8 - (anchor.offset || 0);
    scrollToReaderLine(Math.round(scrollY + rect.top - desiredTop));
    return true;
  };
  ensureReaderBlockIDs();
  let resizeTimer = null;
  window.addEventListener('resize', () => {
    if (!window.__readerResizeAnchor) {
      const maxStart = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
      window.__readerResizeRatioStart = maxStart > 0 ? (window.scrollY / maxStart) : 0;
      window.__readerCaptureResizeAnchor();
    }
    if (resizeTimer) clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      const ok = window.__readerRestoreResizeAnchor();
      if (!ok) {
        const ratio = typeof window.__readerResizeRatioStart === 'number' ? window.__readerResizeRatioStart : 0;
        const maxAfter = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
        window.scrollTo(0, ratio * maxAfter);
      }
      window.__readerResizeAnchor = null;
      alignReaderTop();
      window.__readerResizeRatioStart = null;
    }, 140);
  }, { passive: true });
  document.addEventListener('click', (event) => {
    const popover = document.getElementById('reader-footnote-popover');
    if (popover && event.target && popover.contains(event.target)) {
      return;
    }
    const anchor = event.target && event.target.closest ? event.target.closest('a[href]') : null;
    if (!anchor) {
      closeFootnotePopover();
      return;
    }
    const href = anchor.getAttribute('href') || '';
    const lower = href.toLowerCase();
    if (!href || lower.startsWith('javascript:') || lower.startsWith('mailto:')) return;
    const isExternal = lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('mailto:');
    if (isExternal) return;
    const isInternal = href.startsWith('#') || (!lower.includes('://')) || lower.startsWith('file://') || href.includes('#');
    if (!isInternal) return;
    const target = findTargetForFragment(fragmentFromHref(href));
    if (target && isLikelyFootnoteLink(anchor, target) && showFootnotePopover(anchor, target)) {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    closeFootnotePopover();
    const depth = window.__readerPushPos();
    postReaderMessage({ type: 'stack', depth });
    if (jumpToHref(href)) {
      event.preventDefault();
    }
  }, true);
  let scrollTimer = null;
  window.addEventListener('scroll', () => {
    if (scrollTimer) clearTimeout(scrollTimer);
    scrollTimer = setTimeout(() => {
      const max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
      const ratio = max > 0 ? (window.scrollY / max) : 0;
      const anchor = currentReaderAnchor();
      postReaderMessage({
        type: 'scroll',
        ratio,
        blockID: anchor ? anchor.id : null,
        blockOffset: anchor ? anchor.offset : null
      });
    }, 120);
  }, { passive: true });
})();
