const SOURCES = [
  { id: 'cr', name: 'Crunchyroll News', url: 'https://cr-news-api-service.prd.crunchyrollsvc.com/v1/en-US/rss', kind: 'editorial', language: 'en' },
  { id: 'ann', name: 'Anime News Network', url: 'https://www.animenewsnetwork.com/news/rss.xml?ann-edition=us', kind: 'editorial', language: 'en' },
  { id: 'corner', name: 'Anime Corner', url: 'https://animecorner.me/feed/', kind: 'editorial', language: 'en' },
  { id: 'herald', name: 'Anime Herald', url: 'https://animeherald.com/feed/', kind: 'editorial', language: 'en' },
  { id: 'jp-aa', name: 'Anime! Anime!', url: 'https://animeanime.jp/rss20/index.rdf', kind: 'editorial', language: 'ja' },
  { id: 'jp-natalie', name: 'Comic Natalie', url: 'https://natalie.mu/comic/feed/news', kind: 'editorial', language: 'ja' },
  { id: 'mal', name: 'MyAnimeList News', url: 'https://myanimelist.net/rss/news.xml', kind: 'editorial', language: 'en' },
  { id: 'otakuusa', name: 'Otaku USA', url: 'https://otakuusamagazine.com/feed/', kind: 'editorial', language: 'en' },
  { id: 'uk', name: 'Anime UK News', url: 'https://animeuknews.net/feed/', kind: 'editorial', language: 'en' },
  { id: 'anitrendz', name: 'Anime Trending', url: 'https://anitrendz.net/news/feed/', kind: 'editorial', language: 'en' },
  { id: 'hidive-press', name: 'HIDIVE Press', url: 'https://news.hidive.com/press', kind: 'official', language: 'en', html: true },
  { id: 'toei-press', name: 'Toei Animation News', url: 'https://www.toei-animation.com/news/', kind: 'official', language: 'en', html: true },
  { id: 'sony-press', name: 'Sony Pictures Press', url: 'https://www.sonypictures.com/corp/press.html', kind: 'official', language: 'en', html: true },
  { id: 'yt-aniplex-us', name: 'Aniplex USA', url: 'https://www.youtube.com/feeds/videos.xml?channel_id=UCDb0peSmF5rLX7BvuTcJfCw', kind: 'official', language: 'en' },
  { id: 'yt-muse', name: 'Muse Asia', url: 'https://www.youtube.com/feeds/videos.xml?channel_id=UCGbshtvS9t-8CW11W7TooQg', kind: 'official', language: 'en' },
  { id: 'yt-anione', name: 'Ani-One Asia', url: 'https://www.youtube.com/feeds/videos.xml?channel_id=UC0wNSTMWIL3qaorLx0jie6A', kind: 'official', language: 'en' },
  { id: 'yt-toho', name: 'TOHO animation', url: 'https://www.youtube.com/feeds/videos.xml?channel_id=UC14Yc2Qv92DMuyNRlHvpo2Q', kind: 'official', language: 'ja' },
  { id: 'yt-cr', name: 'Crunchyroll', url: 'https://www.youtube.com/feeds/videos.xml?channel_id=UC6pGDc4bFGD1_36IKv3FnYg', kind: 'official', language: 'en' },
  { id: 'india-discovery', name: 'India Anime News', url: 'https://news.google.com/rss/search?q=anime+Hindi+dub+when:7d&hl=en-IN&gl=IN&ceid=IN:en', kind: 'discovery', language: 'en' },
  { id: 'global-discovery', name: 'Global Anime Announcements', url: 'https://news.google.com/rss/search?q=anime+season+announcement+when:7d&hl=en-US&gl=US&ceid=US:en', kind: 'discovery', language: 'en' },
];

const decode = value =>
  String(value || '')
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .trim();

const stripTags = value =>
  decode(value)
    .replace(/<br\s*\/?\s*>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

const pick = (block, tag) => {
  const escaped = tag.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const match = block.match(new RegExp('<' + escaped + '(?:\\s[^>]*)?>([\\s\\S]*?)<\\/' + escaped + '>', 'i'));
  return match ? decode(match[1]) : '';
};

const attr = (tag, name) => {
  const match = String(tag || '').match(new RegExp('(?:^|\\s)' + name + '\\s*=\\s*["\\\']([^"\\\']+)["\\\']', 'i'));
  return match ? decode(match[1]) : '';
};

function safeUrl(value, base) {
  try {
    const url = new URL(decode(value), base);
    if (url.protocol !== 'https:' && url.protocol !== 'http:') return '';
    url.hash = '';
    for (const key of [...url.searchParams.keys()]) {
      if (/^(utm_.+|fbclid|gclid)$/i.test(key)) url.searchParams.delete(key);
    }
    return url.href;
  } catch (_) {
    return '';
  }
}

function imageFrom(block, base) {
  const tags = [...block.matchAll(/<(?:media:content|media:thumbnail|enclosure)\b[^>]*>/gi)];
  for (const match of tags) {
    const type = attr(match[0], 'type');
    const image = safeUrl(attr(match[0], 'url'), base);
    if (image && (!type || type.startsWith('image/'))) return image;
  }
  const html = pick(block, 'description') || pick(block, 'content:encoded') || pick(block, 'summary');
  const image = html.match(/<img[^>]+(?:src|data-src)=["']([^"']+)["']/i);
  return image ? safeUrl(image[1], base) : '';
}

function categoryFor(title) {
  if (/hindi|हिंदी|ヒンディー/i.test(title)) return 'hindi';
  if (/\bdub(?:bed)?\b|吹替/i.test(title)) return 'dub';
  if (/trailer|teaser|予告|\bPV\b/i.test(title)) return 'trailer';
  if (/delay|postpon|延期/i.test(title)) return 'delay';
  if (/season|sequel|premiere|release date|放送|続編|新作/i.test(title)) return 'release';
  return 'news';
}

function isRelevant(title) {
  return /anime|manga|season|episode|trailer|dub|アニメ|漫画|放送|劇場版|続編|新作/i.test(title) &&
    !/cosplay|merchandise|figure|sale|ranking|poll/i.test(title);
}

function shouldInclude(item, source) {
  const publishedAt = Date.parse(item.date || '');
  if (Number.isFinite(publishedAt)) {
    const age = Date.now() - publishedAt;
    if (age > 14 * 24 * 60 * 60 * 1000 || age < -60 * 60 * 1000) return false;
  }
  if (source.kind === 'discovery') return isRelevant(item.title);
  if (source.url.includes('youtube.com/feeds/')) {
    return /trailer|teaser|announcement|premiere|dub|予告|\bPV\b|新作/i.test(item.title);
  }
  if (source.kind === 'official') return isRelevant(item.title);
  return !/review|cosplay|merchandise|figure|ranking|poll/i.test(item.title);
}

function parseFeed(xml, source) {
  const items = [];
  for (const match of xml.matchAll(/<(item|entry)\b[^>]*>([\s\S]*?)<\/\1>/gi)) {
    const block = match[2];
    const title = stripTags(pick(block, 'title'));
    const atomLink = [...block.matchAll(/<link\b[^>]*>/gi)]
      .map(value => value[0])
      .find(value => !attr(value, 'rel') || attr(value, 'rel') === 'alternate');
    const url = safeUrl(stripTags(pick(block, 'link')) || attr(atomLink, 'href'), source.url);
    const dateRaw = stripTags(
      pick(block, 'pubDate') || pick(block, 'published') || pick(block, 'updated') || pick(block, 'dc:date'),
    );
    const parsedDate = Date.parse(dateRaw);
    const excerpt = stripTags(pick(block, 'description') || pick(block, 'summary') || pick(block, 'content:encoded'));
    if (!title || !url) continue;
    items.push({
      title,
      url,
      date: Number.isFinite(parsedDate) ? new Date(parsedDate).toISOString() : null,
      excerpt: excerpt.slice(0, 700),
      imageUrl: imageFrom(block, source.url),
      sourceId: source.id,
      sourceName: source.name,
      sourceKind: source.kind,
      language: source.language,
      category: categoryFor(title),
    });
    if (items.length >= 20) break;
  }
  return items;
}

function parseStructuredArticles(html, source) {
  const items = [];
  let visited = 0;
  const visit = (node, depth = 0) => {
    if (!node || typeof node !== 'object' || depth > 10 || visited++ > 2500) return;
    if (Array.isArray(node)) {
      node.forEach(value => visit(value, depth + 1));
      return;
    }
    const types = Array.isArray(node['@type']) ? node['@type'] : [node['@type']];
    if (types.some(type => ['NewsArticle', 'Article', 'BlogPosting', 'PressRelease'].includes(type))) {
      const title = stripTags(node.headline || node.name || '');
      const url = safeUrl(node.url || node.mainEntityOfPage?.['@id'] || node.mainEntityOfPage, source.url);
      const parsedDate = Date.parse(node.datePublished || node.dateCreated || '');
      const rawImage = Array.isArray(node.image) ? node.image[0] : node.image;
      const imageUrl = safeUrl(typeof rawImage === 'string' ? rawImage : rawImage?.url, source.url);
      if (title && url) {
        items.push({
          title,
          url,
          date: Number.isFinite(parsedDate) ? new Date(parsedDate).toISOString() : null,
          excerpt: stripTags(node.description || '').slice(0, 700),
          imageUrl,
          sourceId: source.id,
          sourceName: source.name,
          sourceKind: source.kind,
          language: source.language,
          category: categoryFor(title),
        });
      }
    }
    Object.values(node).forEach(value => {
      if (typeof value === 'object') visit(value, depth + 1);
    });
  };
  for (const match of html.matchAll(/<script\b[^>]*type\s*=\s*["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi)) {
    try {
      visit(JSON.parse(match[1]));
    } catch (_) {}
  }
  return items.slice(0, 20);
}

async function fetchSource(source) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 9000);
  try {
    const response = await fetch(source.url, {
      signal: controller.signal,
      redirect: 'follow',
      headers: {
        Accept: source.html
          ? 'text/html,application/xhtml+xml,application/xml;q=0.8'
          : 'application/rss+xml,application/atom+xml,application/xml,text/xml;q=0.9,*/*;q=0.5',
        'User-Agent': 'AniDash/4.0 (+https://anidashweb.vercel.app)',
      },
    });
    if (!response.ok) throw new Error('HTTP ' + response.status);
    const body = await response.text();
    if (body.length > 2_000_000) throw new Error('Response too large');
    const parsed = source.html ? parseStructuredArticles(body, source) : parseFeed(body, source);
    const items = parsed.filter(item => shouldInclude(item, source));
    return { source: { ...source, status: items.length ? 'available' : 'empty' }, items };
  } catch (error) {
    return {
      source: {
        ...source,
        status: 'unavailable',
        error: error?.name === 'AbortError' ? 'Timed out' : String(error?.message || error),
      },
      items: [],
    };
  } finally {
    clearTimeout(timer);
  }
}

function normalizeTitle(value) {
  return stripTags(value).normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

function deduplicate(items) {
  const byUrl = new Set();
  const byTitle = new Set();
  return items
    .sort((a, b) => Date.parse(b.date || 0) - Date.parse(a.date || 0))
    .filter(item => {
      const title = normalizeTitle(item.title);
      if (byUrl.has(item.url) || (title && byTitle.has(title))) return false;
      byUrl.add(item.url);
      if (title) byTitle.add(title);
      return true;
    })
    .slice(0, 150);
}

export default async function handler(req, res) {
  if (req.method !== 'GET') return res.status(405).json({ error: 'Method not allowed' });
  res.setHeader('Cache-Control', 's-maxage=300, stale-while-revalidate=1800');

  const results = await Promise.all(SOURCES.map(fetchSource));
  const items = deduplicate(results.flatMap(result => result.items));
  const sources = results.map(result => {
    const { id, name, kind, language, status, error } = result.source;
    return { id, name, kind, language, status, itemCount: result.items.length, ...(error ? { error } : {}) };
  });

  const instagramUrl = safeUrl(
    process.env.ANIDASH_INSTAGRAM_URL ||
      'https://www.instagram.com/anidash.official/',
  );
  const social = instagramUrl ? { instagramUrl } : {};

  if (!items.length) {
    return res.status(502).json({ error: 'Anime news is temporarily unavailable', items: [], sources, social });
  }
  return res.json({ items, sources, social, generatedAt: new Date().toISOString() });
}
