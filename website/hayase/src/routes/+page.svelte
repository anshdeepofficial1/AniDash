<script lang='ts'>
  import Hammer from 'lucide-svelte/icons/hammer'
  import Link from 'lucide-svelte/icons/link'
  import Rocket from 'lucide-svelte/icons/rocket'
  import { Button } from '$lib/components/ui/button/index.ts'
  import Hero from '$lib/components/ui/hero/hero.svelte'
  import Video from '$lib/components/ui/video/video.svelte'
  import AndroidSvg from '$lib/components/ui/icons/AndroidSVG.svelte'
  import LinuxSvg from '$lib/components/ui/icons/LinuxSVG.svelte'
  import MacOssvg from '$lib/components/ui/icons/MacOSSVG.svelte'
  import WindowsSvg from '$lib/components/ui/icons/WindowsSVG.svelte'
  import IosSvg from '$lib/components/ui/icons/iOSSVG.svelte'
  import ShowcaseCard from '$lib/components/ui/cards/anidash-showcase.svelte'
  import EpisodeList from '$lib/components/ui/episodelist/anidash-library.svelte'

  const tour = [
    { id: 'search', title: 'Search', label: 'Find the right season',
      description: 'Search a title, then narrow the results by year, genre, format or score. Season labels help you tell a sequel from a special.',
      alt: 'Search filters and results for Frieren, including seasons and specials' },
    { id: 'details', title: 'Episodes', label: 'Go straight to your episode',
      description: 'Check the synopsis, add the series to a list and switch between grid and list views. For a long series, choose an arc or enter an episode number.',
      alt: 'Frieren series page with a synopsis, Add to list, episode grid and number jump' },
    { id: 'calendar', title: 'Schedule', label: 'See what airs tonight',
      description: 'Choose a date for episode times in your time zone. Select My List to see only shows you follow, or Today to return to the current day.',
      alt: 'Monthly calendar beside the selected day’s episode times' },
    { id: 'manga', title: 'Manga', label: 'Keep a reading list',
      description: 'Browse manga, manhwa and manhua. Save titles to My Manga or open your own CBZ chapters in page or scrolling mode on this browser.',
      alt: 'Manga catalog with search, My Manga and rows of trending and popular titles' }
  ] as const
  let selected = $state(0)
  let screen = $derived(tour[selected] ?? tour[0])
  let viewer: HTMLDialogElement | undefined = $state()
  function zoom(event: MouseEvent) {
    if (!viewer?.showModal || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    viewer.showModal()
  }
</script>

<Hero />

<div class='w-full max-w-screen-xl mx-auto relative'>
  <Video />
</div>

<div class="w-full max-w-screen-xl mx-auto border-b border-gradient">
  <section id="anidash-go" class="mx-6 my-5 py-14 text-center" aria-labelledby="go-title">
    <h2 id="go-title" class="font-bold text-white text-5xl max-sm:text-3xl leading-tight">AniDash Go on your laptop.</h2>
    <p class="text-muted-foreground text-sm max-w-2xl mx-auto mt-5">Open AniDash Go in your browser to watch anime, track your list and read manga. Connect AniList or MyAnimeList to sync episode counts with Android.</p>

    <div class="go-choices" role="group" aria-label="Desktop screenshots">
      {#each tour as item, i}
        <button type="button" aria-pressed={selected === i} aria-controls="go-preview" onclick={() => selected = i}>{item.title}</button>
      {/each}
    </div>
    <figure id="go-preview" class="max-w-5xl mx-auto">
      <figcaption class="mb-6" aria-live="polite" aria-atomic="true">
        <h3 class="font-bold text-xl">{screen.label}</h3>
        <p class="text-muted-foreground text-sm max-w-xl mx-auto mt-2">{screen.description}</p>
      </figcaption>
      <a class="go-shot" href={'/assets/screenshots/go-' + screen.id + '.svg'} onclick={zoom} aria-label={'Enlarge ' + screen.title + ' screenshot'}>
        <img src={'/assets/screenshots/go-' + screen.id + '.svg'} alt={screen.alt} width="1590" height="954" loading="lazy" />
        <span aria-hidden="true">↗</span>
      </a>
    </figure>
    <div class="flex flex-wrap justify-center gap-4 mt-6">
      <Button href="https://anidashgo.vercel.app/" size="lg">Open AniDash Go</Button>
      <Button href="/watch" variant="secondary" size="lg">Browser guide</Button>
      <Button href="/screens#go" variant="secondary" size="lg">All web screenshots</Button>
    </div>
    <dialog bind:this={viewer} class="go-viewer" aria-label="Desktop screenshot">
      <form method="dialog">
        <span>AniDash Go · {screen.title}</span>
        <button aria-label="Close screenshot">✕</button>
      </form>
      {#if viewer}
        <img src={'/assets/screenshots/go-' + screen.id + '.svg'} alt={screen.alt} width="1590" height="954" />
      {/if}
    </dialog>
  </section>
</div>


<div class='relative'>
  <div class='glow size-[800px] top-0 right-0 absolute pointer-events-none' />
</div>

<div class='w-full max-w-screen-xl mx-auto border-b border-gradient'>
  <div class='my-5 pb-14' id='about'>
    <h1 class='font-bold text-center text-5xl max-sm:text-3xl m-6 leading-tight'>Anime discovery and tracking made simple.</h1>
    <p class='text-muted-foreground font-size-18 text-center pb-5 m-6'>AniDash helps you discover, organize and keep up with your anime.<br />Your favorite series, watch history and library, together in one app.</p>
    <div class='max-w-3xl mx-auto px-6'>
      <p class='text-xs uppercase tracking-[0.25em] text-center text-muted-foreground/80'>Your library, your way</p>
      <p class='text-muted-foreground text-sm text-center mt-2'>AniDash does not host media. Use sources you are authorized to access.</p>
    </div>
    <div class='grid grid-cols-12 pt-5'>
      <div class='md:col-span-4 col-span-12'>
        <div class='m-6'>
          <div class='flex flex-row items-center mb-6'>
            <Rocket size='2rem' />
            <h4 class='font-bold text-xl ml-5'>Discover and watch</h4>
          </div>
          <p class='text-muted-foreground text-sm'>Search and browse anime, explore episode information and enjoy supported playback.</p>
        </div>
      </div>
      <div class='md:col-span-4 col-span-12'>
        <div class='m-6'>
          <div class='flex flex-row items-center mb-6'>
            <Link size='2rem' />
            <h4 class='font-bold text-xl ml-5'>Your personal library</h4>
          </div>
          <p class='text-muted-foreground text-sm'>Keep track of watching, completed and planned anime, ratings and favorites.</p>
        </div>
      </div>
      <div class='md:col-span-4 col-span-12'>
        <div class='m-6'>
          <div class='flex flex-row items-center mb-6'>
            <Hammer size='2rem' />
            <h4 class='font-bold text-xl ml-5'>AI Connect</h4>
          </div>
          <p class='text-muted-foreground text-sm'>Connect compatible AI assistants and manage your watch progress with optional write permissions.</p>
        </div>
      </div>
    </div>
  </div>
</div>

<div class='relative z-30'>
  <div class='glow size-[800px] top-0 left-0 absolute z-30 pointer-events-none' />
</div>

<div class='overflow-clip my-5 relative'>
  <div class='w-full max-w-screen-xl mx-auto'>
    <div class='grid grid-cols-12'>
      <div class='md:col-span-7 col-span-12 items-center flex'>
        <div class='m-6 pr-1'>
          <h1 class='w-full font-bold text-white mb-4 mt-2 text-5xl max-sm:text-3xl leading-snug'>
            All in one spot.
          </h1>
          <p class='text-muted-foreground text-sm'>Browse and discover anime, manage your watchlist, read manga and resume where you left off. Everything is available in one familiar interface.</p>
        </div>
      </div>
      <div class='md:col-span-5 col-span-12 overflow-clip h-[480px] relative justify-center md:justify-end flex'>
        <ShowcaseCard />
        <div class='overlay-gradient-top-bottom absolute top-0 left-0 w-full h-full z-[50] md:hidden pointer-events-none' />
      </div>
    </div>
  </div>
  <div class='overlay-gradient-top-bottom absolute top-0 right-0 w-1/2 h-full z-[100] hidden md:block pointer-events-none' />
</div>

<div class='w-full max-w-screen-xl mx-auto border-t border-gradient'>
  <div class='my-5 py-20'>
    <div class='lg:grid grid-cols-12 flex flex-col-reverse'>
      <div class='md:col-span-6 col-span-12'>
        <div class='m-6'>
          <EpisodeList />
        </div>
      </div>
      <div class='md:col-span-6 col-span-12 items-center flex'>
        <div class='m-6'>
          <h1 class='w-full font-bold text-white mb-4 mt-2 text-5xl max-sm:text-3xl leading-snug'>
            It already does that.
          </h1>
          <p class='text-muted-foreground text-sm'>Feature rich, with a balance of simplicity and customization. Save supported media for offline viewing, personalize themes and keep your watch progress in sync. Local features work without a cloud account.</p>
        </div>
      </div>
    </div>
  </div>

  <div class='border-y border-gradient'>
    <div class='my-5 py-20'>
      <div class='m-6'>
        <h1 class='w-full font-bold text-white mb-4 mt-2 text-5xl max-sm:text-3xl leading-snug text-center'>
          Available everywhere.
        </h1>
        <p class='text-muted-foreground text-sm text-center'>Download native packages for supported platforms, or use AniDash Go in your browser.<br />Choose the version that works for your device.</p>
      </div>
      <div class='platform-grid grid gap-8 p-5 text-white justify-center'>
        <WindowsSvg class='size-10' />
        <MacOssvg class='size-10' />
        <LinuxSvg class='size-10' />
        <AndroidSvg class='size-10' />
        <IosSvg class='size-10' />
        <a href='/watch' class='size-10 flex items-center justify-center' aria-label='Browser app'><Link size='2rem' /></a>
      </div>
    </div>
  </div>

  <div class='mt-16 py-5'>
    <h1 class='w-full font-bold text-white mb-4 mt-2 text-5xl max-sm:text-3xl leading-snug m-6'>AI Connect.</h1>
    <div class='grid grid-cols-1 md:grid-cols-2 gap-4 mx-6 mb-12'>
      <div class='bg-neutral-950 rounded-lg p-8'><h3 class='font-bold text-xl'>Read your anime data</h3><p class='text-muted-foreground text-sm mt-3'>Ask about your progress, viewing statistics, history and preferences.</p></div>
      <div class='bg-neutral-950 rounded-lg p-8'><h3 class='font-bold text-xl'>Optional write access</h3><p class='text-muted-foreground text-sm mt-3'>Update watchlists, mark episodes watched and import supported history with permission.</p></div>
    </div>
    <div class='m-6 pb-8'><Button href='/features#ai-connect' size='lg'>Learn more</Button></div>
  </div>
</div>

<div class='w-full max-w-screen-xl mx-auto border-t border-gradient'>
  <div class='my-5 py-16 text-center m-6'>
    <h1 class='font-bold text-white text-5xl max-sm:text-3xl py-3'>Built in the open.</h1>
    <p class='text-muted-foreground text-sm mb-6'>Explore the project, report issues and follow new releases.</p>
    <div class='flex flex-wrap justify-center gap-4'><Button href='https://github.com/anshdeepofficial1/AniDash' variant='secondary' size='lg'>GitHub</Button><Button href='/screens' variant='secondary' size='lg'>Screenshots</Button><Button href='/changelogs' variant='secondary' size='lg'>Changelog</Button></div>
  </div>
</div>

<div class='bg-neutral-950 border-t border-gradient'>
  <div class='w-full max-w-screen-xl mx-auto pt-5'>
    <div class='pt-5'>
      <div class='m-6 my-0 items-center flex flex-col'>
        <h1 class='w-full font-bold text-white mb-4 mt-2 text-5xl max-sm:text-3xl leading-snug text-center'>
          ANIDASH
        </h1>
        <p class='text-muted-foreground text-sm text-center mb-5'>Start exploring your anime library right here. Right now. Get started by<br />clicking the download button below.</p>
        <Button href='/downloads' class='font-bold text-lg' size='lg'>Download</Button>
        <div class='h-[180px] w-full overflow-clip mt-5 pt-5'>
          <div class='flex justify-center gap-5'><img src='/assets/screenshots/home.jpg' alt='AniDash home' class='w-44 rounded-lg' /><img src='/assets/screenshots/discover.jpg' alt='AniDash discover' class='w-44 rounded-lg' /><img src='/assets/screenshots/library.jpg' alt='AniDash library' class='w-44 rounded-lg hidden sm:block' /></div>
        </div>
      </div>
    </div>
  </div>
</div>

<style>
  @media(max-width:640px){.glow{display:none}}
  .glow {
    background-image: radial-gradient(circle farthest-side,rgba(255,255,255,.075),hsla(0,0%,100%,0));
  }
  .glow.left-0 {
    transform: translate(-70%, -20%);
  }
  .glow.right-0 {
    transform: translate(70%, -60%);
  }
  .overlay-gradient-top-bottom {
    background: linear-gradient(0deg, #000 0%, #0000 25%, #0000 75%, #000);
  }

  .platform-grid {
    grid-template-columns: 4rem 4rem 4rem;
    grid-template-rows: 4rem 4rem;
  }

  .go-choices { display:flex; flex-wrap:wrap; justify-content:center; gap:8px; margin:28px auto 24px }
  .go-choices button,.go-viewer button { background:#171717; border:1px solid #343434; color:#e5e5e5; border-radius:6px; padding:10px 18px; font-size:14px; font-weight:700; line-height:20px }
  .go-choices button:hover,.go-viewer button:hover { background:#303030 }
  .go-choices button[aria-pressed="true"] { background:#fafafa; border-color:#fafafa; color:#0a0a0a }
  .go-shot { position:relative; display:block; overflow:hidden; border-radius:10px; border:1px solid #333; cursor:zoom-in }
  .go-shot:hover { border-color:#777 }
  .go-shot span { position:absolute; right:12px; bottom:12px; padding:5px 10px; background:#111d; color:white; border:1px solid #ffffff35; border-radius:6px }
  .go-shot img { width:100%; aspect-ratio:5/3; height:auto }
  .go-viewer { position:fixed; margin:auto; max-width:96vw; max-height:95dvh; border:1px solid #444; border-radius:12px; color:white; background:#111111; padding:12px }
  .go-viewer::backdrop { background:#000d; backdrop-filter:blur(8px) }
  .go-viewer img { width:auto; max-height:calc(95dvh - 85px); object-fit:contain; border-radius:8px }
  .go-viewer form { display:flex; justify-content:space-between; align-items:center; gap:10px; padding:0 0 8px 4px; font-weight:700 }
  @media(max-width:600px) {
    .go-choices { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)) }
    .go-choices button { padding:10px 4px }
    .go-shot span { bottom:5px; right:5px; padding:3px 7px; font-size:13px }
  }
</style>
