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
</script>

<Hero />

<div class='w-full max-w-screen-xl mx-auto relative'>
  <Video />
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
    background-image: radial-gradient(circle farthest-side,rgba(255,0,182,.15),hsla(0,0%,100%,0));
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
</style>
