<script lang="ts">
  import ArrowUpRight from 'lucide-svelte/icons/arrow-up-right'
  import ArrowRight from 'lucide-svelte/icons/arrow-right'
  import Monitor from 'lucide-svelte/icons/monitor'
  import Smartphone from 'lucide-svelte/icons/smartphone'
  import Download from 'lucide-svelte/icons/download'
  import Maximize from 'lucide-svelte/icons/maximize-2'
  import Close from 'lucide-svelte/icons/x'
  import Search from 'lucide-svelte/icons/search'
  import ListVideo from 'lucide-svelte/icons/list-video'
  import Calendar from 'lucide-svelte/icons/calendar-days'
  import Book from 'lucide-svelte/icons/book-open'

  const go = 'https://anidashgo.vercel.app/'
  const repo = 'https://github.com/anshdeepofficial1/AniDash'
  const tour = [
    { id: 'search', icon: Search, title: 'Search', label: 'Find the right season',
      description: 'Search a title, then narrow the results by year, genre, format or score. Season labels help you tell a sequel from a special.',
      alt: 'Search filters and results for Frieren, including seasons and specials' },
    { id: 'details', icon: ListVideo, title: 'Episodes', label: 'Go straight to your episode',
      description: 'Check the synopsis, add the series to a list and switch between grid and list views. For a long series, choose an arc or enter an episode number.',
      alt: 'Frieren series page with a synopsis, Add to list, episode grid and number jump' },
    { id: 'calendar', icon: Calendar, title: 'Schedule', label: 'See what airs tonight',
      description: 'Choose a date for episode times in your time zone. Select My List to see only shows you follow, or Today to return to the current day.',
      alt: 'Monthly calendar beside the selected day’s episode times' },
    { id: 'manga', icon: Book, title: 'Manga', label: 'Keep a reading list',
      description: 'Browse manga, manhwa and manhua. Save titles to My Manga or open your own CBZ chapters in page or scrolling mode on this browser.',
      alt: 'Manga catalog with search, My Manga and rows of trending and popular titles' }
  ] as const
  const android: [string, string, string][] = [
    ['discover', 'Find a show', 'Browse by genre or use Short on Time? to find an episode that fits your break.'],
    ['episodes', 'Follow an arc', 'Find your next episode by number or arc. Hide thumbnails with Spoiler Shield.'],
    ['player-controls', 'Set up playback', 'Choose available audio, subtitles and quality. Adjust speed and skip controls.'],
    ['downloads', 'Watch offline', 'Queue supported episodes by series and pick up from the same local progress.'],
    ['library', 'Track your progress', 'Keep favorites, ratings and watch status together. Start locally or connect a tracker.']
  ]
  let selected = $state(0)
  let screen = $derived(tour[selected] ?? tour[0])
  let viewer: HTMLDialogElement | undefined = $state()
  function zoom(event: MouseEvent) {
    if (!viewer?.showModal || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    viewer.showModal()
  }
</script>

<div class="product">
  <section class="intro band" aria-labelledby="intro-title">
    <div class="copy">
      <p class="kicker"><Smartphone size={16} /> Android <span aria-hidden="true">/</span> <Monitor size={17} /> Web</p>
      <h1 id="intro-title">Your anime,<br />from phone <br />to <em>laptop.</em></h1>
      <p class="lead">Download episodes on Android or open AniDash Go in your browser. Connect a tracker to keep your place across devices.</p>
      <div class="actions">
        <a class="cta primary" href={go}>Open AniDash Go <ArrowUpRight size={18} /></a>
        <a class="cta" href="/downloads"><Download size={17} /> Get the app</a>
      </div>
      <a class="link" href="#about">Explore the desktop tour <ArrowRight size={16} /></a>
    </div>
    <figure class="devices">
      <div class="laptop">
        <img src="/assets/screenshots/go-details.svg" alt="AniDash Go on a laptop showing a series and its episodes" width="1590" height="954" fetchpriority="high" />
      </div>
      <img class="phone" src="/assets/screenshots/home.jpg" width="760" height="1689" alt="AniDash for Android showing the home spotlight" />
    </figure>
  </section>

  <section class="band story" id="about" aria-labelledby="web-title">
    <div class="section-heading">
      <div>
        <p class="kicker"><Monitor size={17} /> AniDash Go</p>
        <h2 id="web-title">A closer look at the web app.</h2>
      </div>
      <a class="link" href="/watch">Browser guide <ArrowRight size={17} /></a>
    </div>
    <div class="chooser" role="group" aria-label="Desktop screenshots">
      {#each tour as item, i}
        <button type="button" aria-pressed={selected === i} aria-controls="desktop-preview" onclick={() => selected = i}>
          <item.icon size={18} />{item.title}
        </button>
      {/each}
    </div>
    <div class="peek" id="desktop-preview">
      <div class="explain">
        <div aria-live="polite" aria-atomic="true">
          <span class="number">0{selected + 1} / 0{tour.length}</span>
          <h3>{screen.label}</h3>
          <p>{screen.description}</p>
        </div>
        <a class="link" href={go}>Open AniDash Go <ArrowUpRight size={17} /></a>
      </div>
      <a class="preview" href={'/assets/screenshots/go-' + screen.id + '.svg'} onclick={zoom} aria-label={'Enlarge ' + screen.title + ' screenshot'}>
        {#key screen.id}
          <img src={'/assets/screenshots/go-' + screen.id + '.svg'} alt={screen.alt} width="1590" height="954" loading="lazy" />
        {/key}
        <span><Maximize size={17} /></span>
      </a>
    </div>
    <noscript><a href="/screens#shots-go">See all four desktop screenshots</a></noscript>
  </section>

  <section class="band story" aria-labelledby="android-title">
    <div class="section-heading">
      <div>
        <p class="kicker"><Smartphone size={16} /> AniDash for Android</p>
        <h2 id="android-title">Take a series with you.</h2>
      </div>
      <a class="link" href="/screens">View all screenshots <ArrowRight size={17} /></a>
    </div>
    <div class="strip">
      {#each android as [id, title, description]}
        <a class="native" href={'/assets/screenshots/' + id + '.jpg'}>
          <h3>{title}</h3>
          <p>{description}</p>
          <img src={'/assets/screenshots/' + id + '.jpg'} alt={'AniDash on Android · ' + title} width="760" height="1689" loading="lazy" decoding="async" />
        </a>
      {/each}
    </div>
    <div class="actions">
      <a class="cta primary" href="/downloads"><Download size={17} /> Download for Android</a>
      <a class="link" href="/features">All features <ArrowRight size={16} /></a>
    </div>
  </section>

  <section class="band story" aria-labelledby="sync-title">
    <p class="kicker">Library &amp; sync</p>
    <h2 id="sync-title">Where did I leave off?</h2>
    <div class="answers">
      <div>
        <h3>On this device</h3>
        <p>Continue Watching remembers your last episode. Use local mode without an account. Downloads and imported chapters stay on the device that saved them.</p>
      </div>
      <div>
        <h3>On another screen</h3>
        <p>Connect AniList or MyAnimeList to sync episode counts. AniList can also restore the playback position with compatible players.</p>
        <a class="link" href="/watch#pair">Pair a laptop <ArrowRight size={15} /></a>
      </div>
      <div>
        <h3>Ask your assistant</h3>
        <p>With AI Connect, a compatible assistant can read your synced library and watch history. You choose whether it can update progress or change a list.</p>
        <a class="link" href="/features#ai-connect">Set up AI Connect <ArrowRight size={15} /></a>
      </div>
    </div>
  </section>

  <section class="band end" aria-labelledby="start-title">
    <div>
      <h2 id="start-title">Choose your screen.</h2>
      <p>Check native builds or start in your browser with no install.</p>
      <div class="actions">
        <a class="cta primary" href={go}>Open AniDash Go <ArrowUpRight size={17} /></a>
        <a class="cta" href="/platforms">Compare platforms</a>
      </div>
    </div>
    <div class="resources">
      <a href={repo}>GitHub <ArrowUpRight size={16} /></a>
      <a href="/changelogs">Release notes <ArrowRight size={16} /></a>
      <a href={repo + '/issues'}>Report an issue <ArrowUpRight size={16} /></a>
    </div>
  </section>
  <p class="band notice">AniDash does not host media. Use sources you have permission to access. Playback, languages and downloads vary by source and device.</p>

  <dialog bind:this={viewer} aria-label="Desktop screenshot">
    <form method="dialog">
      <span>AniDash Go · {screen.title}</span>
      <button aria-label="Close screenshot"><Close size={20} /></button>
    </form>
    {#if viewer}
      <img src={'/assets/screenshots/go-' + screen.id + '.svg'} alt={screen.alt} width="1590" height="954" />
    {/if}
  </dialog>
</div>

<style>
  .product {
    --pink:#ffa1ca; --muted:#b2b2bd; --line:#29292f;
    color:#fbfbfc; font-size:16px; line-height:1.55;
    background:radial-gradient(ellipse 54% 430px at 76% 280px, #41223870,transparent);
  }
  .band { width:min(1240px,calc(100% - 96px)); margin-inline:auto }
  .intro { display:grid; grid-template-columns:minmax(360px, .86fr) 1.32fr; gap:5%; align-items:center; padding:clamp(64px,7vw,110px) 0 }
  .product p { color:var(--muted); text-wrap:pretty }
  .product .kicker { display:flex; align-items:center; gap:9px; text-transform:uppercase; color:var(--pink); font-size:12px; letter-spacing:.14em; font-weight:850; margin-bottom:16px }
  .kicker span { color:#885a74; margin:0 3px }
  h1,h2,h3 { font-weight:850; text-wrap:balance; letter-spacing:-.045em; line-height:1.08 }
  h1 { font-size:clamp(54px,5.7vw,83px); line-height:1.01; letter-spacing:-.058em; font-weight:900 }
  em { color:var(--pink); font-style:normal }
  .lead { font-size:clamp(16px,1.35vw,19px); max-width:42ch; margin-top:24px }
  .actions { display:flex; gap:12px; flex-wrap:wrap; margin-top:28px; align-items:center }
  .cta,.link { display:inline-flex; align-items:center; justify-content:center; gap:9px; font-weight:800; font-size:15px; transition:background .2s,color .2s }
  .cta { min-height:48px; padding:10px 19px; border-radius:12px; color:white; background:#17171b; border:1px solid #ffffff24 }
  .cta:hover { background:#29292f }
  .primary { color:#0e0b10; background:white }
  .primary:hover { background:var(--pink) }
  .link { color:#f6d5e3; font-size:14px; min-height:40px }
  .link:hover,.resources a:hover { color:var(--pink); text-decoration:underline; text-underline-offset:4px }
  .copy .link { margin-top:14px }
  .devices { position:relative; width:100%; padding:7% 0 9% 3%; isolation:isolate }
  .devices::before { content:""; position:absolute; z-index:-1; inset:10% 5%; background:linear-gradient(120deg,#5f487b,#934862); filter:blur(65px); opacity:.36 }
  .laptop { width:91%; position:relative; padding:1.2%; border-radius:3.3% / 5%; border:1px solid #b8b5bf; background:#07070a; box-shadow:inset 0 0 0 2px #48444a,0 24px 44px #0008 }
  .laptop img { border-radius:1.7% / 2.9% }
  .laptop::after { content:""; position:absolute; inset:auto -6% -3.5%; height:4.6%; border-radius:2px 2px 4% 4% / 2px 2px 95% 95%; background:linear-gradient(90deg,#645f69,#c9c7ce 4%,#686270 41%,#38343b 42%,#38343b 58%,#686270 59%,#c9c7ce 96%,#454049); box-shadow:inset 0 -5px 5px #0009 }
  .phone { position:absolute; width:22%; right:0; bottom:4%; border-radius:14% / 6.4%; border:clamp(3px,.4vw,6px) solid #09090a; outline:1px solid #918b9b; box-shadow:-12px 16px 35px #000c }
  .story,.end { border-top:1px solid var(--line); padding:clamp(54px,6.5vw,90px) 0 }
  .section-heading,.end { display:flex; align-items:flex-end; justify-content:space-between; gap:16px; flex-wrap:wrap }
  h2 { font-size:clamp(34px,4vw,55px) }
  .chooser { display:flex; gap:6px; margin:30px 0 24px; flex-wrap:wrap }
  .chooser button { display:flex; align-items:center; justify-content:center; gap:9px; font-size:15px; padding:11px 19px; border-radius:24px; font-weight:750; color:#cbcad1; border:1px solid var(--line); transition:background .18s }
  .chooser button:hover { background:#19191f }
  .chooser button[aria-pressed="true"] { background:var(--pink); border-color:var(--pink); color:#210f19 }
  .peek { display:grid; align-items:center; grid-template-columns:1fr 2.2fr; gap:clamp(24px,4vw,60px); background:#0d0d11; padding:clamp(24px,3vw,42px); border:1px solid var(--line); border-radius:24px }
  .number { font-size:12px; letter-spacing:.16em; color:var(--pink); font-weight:850; font-variant-numeric:tabular-nums }
  h3 { font-size:24px; letter-spacing:-.025em; margin-bottom:13px }
  .peek h3 { font-size:clamp(27px,2.6vw,37px); margin-top:16px }
  .peek .link,.answers .link { margin-top:14px }
  .preview { position:relative; display:block; border-radius:13px; outline:1px solid #ffffff25; cursor:zoom-in; box-shadow:0 12px 32px #0006; overflow:hidden }
  .preview img { aspect-ratio:5/3; width:100%; animation:reveal .22s ease-out }
  @keyframes reveal { from { opacity:.55 } }
  .preview span { position:absolute; bottom:12px; right:12px; display:grid; place-items:center; width:38px; height:38px; border-radius:10px; color:white; border:1px solid #ffffff42; background:#121215e6 }
  .preview:hover span { background:#513546 }
  dialog { position:fixed; margin:auto; max-width:96vw; max-height:95dvh; border:1px solid #44434d; border-radius:16px; color:white; background:#101013; padding:12px }
  dialog::backdrop { background:#000e; backdrop-filter:blur(8px) }
  dialog img { width:auto; max-height:calc(95dvh - 85px); object-fit:contain; border-radius:8px }
  form { display:flex; justify-content:space-between; align-items:center; gap:10px; padding:0 0 8px 6px; font-weight:750 }
  form button { display:grid; place-items:center; width:42px; height:42px; border-radius:50%; background:#28282d }
  .strip { display:grid; grid-template-columns:repeat(5,minmax(0,1fr)); gap:clamp(14px,1.8vw,28px); margin-top:42px }
  .native { display:flex; flex-direction:column }
  .native h3 { font-size:clamp(18px,1.6vw,22px) }
  .native p { font-size:14px; padding-bottom:22px }
  .native img { margin-top:auto; border:1px solid #34343b; border-radius:8% / 3.6%; transition:transform .22s }
  .native:hover img { transform:translateY(-5px) }
  .story .actions { gap:24px }
  .answers { display:grid; grid-template-columns:repeat(3,minmax(0,1fr)); gap:5%; margin-top:42px }
  .answers > div { border-top:1px solid #44353e; padding-top:22px }
  .end { align-items:center; padding-bottom:42px }
  .end p { margin-top:14px }
  .resources { width:32%; min-width:245px }
  .resources a { display:flex; justify-content:space-between; align-items:center; border-bottom:1px solid var(--line); padding:14px 0; font-weight:750 }
  .product .notice { padding-bottom:44px; font-size:13px; color:#aaa9b6 }
  @media (max-width:1060px) {
    .band { width:calc(100% - 64px) }
    .intro { gap:3% }
    .strip { grid-template-columns:repeat(3,minmax(0,1fr)); gap:32px 20px }
    .peek { grid-template-columns:1fr 1.65fr }
  }
  @media (max-width:850px) {
    .intro { display:flex; flex-direction:column; gap:24px; padding:52px 0 32px; text-align:center }
    .copy .kicker,.copy .actions { justify-content:center }
    h1 { font-size:clamp(48px,9vw,68px) }
    h1 br:nth-of-type(2) { display:none }
    .copy h1 { max-width:12ch; margin-inline:auto }
    .lead { margin-inline:auto }
    .devices { max-width:600px }
    .peek { grid-template-columns:1fr; gap:18px }
    .peek h3 { margin-top:9px }
    .answers { grid-template-columns:1fr; gap:28px; margin-top:24px }
    .section-heading { gap:6px }
    .chooser { margin-top:20px }
    .resources { width:100% }
  }
  @media (max-width:660px) {
    .band { width:calc(100% - 36px) }
    .intro { padding-top:38px; gap:12px }
    .product { background:radial-gradient(ellipse 85% 280px at 50% 540px, #43243e87, transparent) }
    .lead { font-size:16px; margin-top:18px }
    .cta { padding:10px 14px; gap:7px; font-size:14px }
    .actions,.story .actions { gap:9px; margin-top:22px }
    .copy .link { margin-top:10px }
    .chooser { display:grid; grid-template-columns:1fr 1fr; gap:9px }
    .chooser button { padding:10px 5px; font-size:14px }
    .peek { padding:20px 14px 14px; border-radius:17px }
    .peek p,.answers p { font-size:15px }
    .peek .link { margin-top:6px }
    .preview span { width:32px; height:32px; bottom:6px; right:6px }
    .strip { grid-template-columns:repeat(2,minmax(0,1fr)); gap:28px 14px; margin-top:24px }
    .native:last-child { grid-column:1 / -1; display:grid; grid-template-columns:1fr 42%; align-content:center; column-gap:20px; align-items:end }
    .native:last-child img { grid-column:2; grid-row:1/3 }
    .native:last-child p { align-self:start }
    .native p { font-size:13px; line-height:1.45; padding-bottom:16px }
    .product .kicker { margin-bottom:12px }
  }
  @media (max-width:365px) {
    .copy .actions .cta { width:100% }
    h1 { font-size:42px }
    .resources { min-width:0 }
  }
</style>
