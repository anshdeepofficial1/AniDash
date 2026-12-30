<script lang='ts'>
  import Rocket from 'lucide-svelte/icons/rocket'
  import ListChecks from 'lucide-svelte/icons/list-checks'
  import Link from 'lucide-svelte/icons/link'
  import { Button } from '$lib/components/ui/button/index.ts'
  import Hero from '$lib/components/ui/hero/hero.svelte'
  import Video from '$lib/components/ui/video/video.svelte'
  import WindowsSvg from '$lib/components/ui/icons/WindowsSVG.svelte'
  import MacOssvg from '$lib/components/ui/icons/MacOSSVG.svelte'
  import LinuxSvg from '$lib/components/ui/icons/LinuxSVG.svelte'
  import AndroidSvg from '$lib/components/ui/icons/AndroidSVG.svelte'
  import IosSvg from '$lib/components/ui/icons/iOSSVG.svelte'
  import Card from '$lib/components/ui/features/card.svelte'
</script>
<Hero />
<div class='w-full max-w-screen-xl mx-auto relative'><Video /></div>
<div class='relative'><div class='glow size-[800px] top-0 right-0 absolute pointer-events-none'></div></div>
<div class='w-full max-w-screen-xl mx-auto border-b border-gradient'>
  <div class='my-5 pb-14' id='about'>
    <h2 class='font-bold text-center text-4xl sm:text-5xl m-6 leading-tight'>Your anime routine, simplified.</h2>
    <p class='text-muted-foreground text-center pb-5 m-6'>Discover new series, keep track of your library, enjoy supported playback and read manga.<br />Use local features without an account or enable optional cloud sync.</p>
    <div class='grid grid-cols-12 pt-5'>
      <div class='md:col-span-4 col-span-12'><div class='m-6'><div class='flex flex-row items-center mb-6'><Rocket size='2rem' /><h3 class='font-bold text-xl ml-5'>Discover and watch</h3></div><p class='text-muted-foreground text-sm'>Browse trending and upcoming anime, explore episode information, then use supported media sources.</p></div></div>
      <div class='md:col-span-4 col-span-12'><div class='m-6'><div class='flex flex-row items-center mb-6'><ListChecks size='2rem' /><h3 class='font-bold text-xl ml-5'>Your personal library</h3></div><p class='text-muted-foreground text-sm'>Track progress, ratings, favorites and watchlists. Sync compatible data across your devices.</p></div></div>
      <div class='md:col-span-4 col-span-12'><div class='m-6'><div class='flex flex-row items-center mb-6'><Link size='2rem' /><h3 class='font-bold text-xl ml-5'>AI Connect</h3></div><p class='text-muted-foreground text-sm'>Connect a supported AI assistant through custom MCP and selectively grant read or write access to your own anime data.</p></div></div>
    </div>
  </div>
</div>
<div class='relative'><div class='glow size-[800px] top-0 left-0 absolute pointer-events-none'></div></div>
<div class='overflow-clip my-5 relative'>
  <div class='w-full max-w-screen-xl mx-auto grid grid-cols-12 items-center'>
    <div class='md:col-span-7 col-span-12 items-center flex'><div class='m-6 pr-1'><h2 class='w-full font-bold text-white mb-4 mt-2 text-4xl sm:text-5xl leading-snug'>All in one spot.</h2><p class='text-muted-foreground text-base'>Your home, discovery and watchlist, designed around anime. Find your next title and return to exactly where you left off.</p><div class='mt-7'><Button href='/screens' variant='secondary' size='lg'>See app screenshots ↗</Button></div></div></div>
    <div class='md:col-span-5 col-span-12 relative justify-center flex py-8 screenshot-stage'>
      <img src='/assets/screenshots/discover.jpg' alt='AniDash discover screen' class='screen side' loading='lazy' />
      <img src='/assets/screenshots/home.jpg' alt='AniDash homepage' class='screen center' loading='lazy' />
    </div>
  </div>
</div>
<div class='w-full max-w-screen-xl mx-auto border-t border-gradient'>
  <div class='my-5 py-16 px-6'>
    <div class='lg:grid grid-cols-12 flex flex-col-reverse items-center gap-8'>
      <div class='md:col-span-6 col-span-12 grid grid-cols-2 gap-4'>
        <Card title='Library' description='Track your series and progress.' image='/assets/screenshots/library.jpg' class='!h-[420px]' />
        <Card title='Downloads' description='Save supported episodes for offline viewing.' image='/assets/screenshots/downloads.jpg' class='!h-[420px]' />
      </div>
      <div class='md:col-span-6 col-span-12 items-center flex'><div class='m-6'><h2 class='w-full font-bold text-white mb-4 mt-2 text-4xl sm:text-5xl leading-snug'>Built around your library.</h2><p class='text-muted-foreground text-base'>Keep your anime organized, read supported manga and manage authorized downloads. No account is needed for local features.</p><div class='mt-6'><Button href='/features' variant='secondary' size='lg'>Explore all features ↗</Button></div></div></div>
    </div>
  </div>
  <div class='border-y border-gradient'>
    <div class='my-5 py-16 px-6 text-center'>
      <h2 class='font-bold text-white mb-4 mt-2 text-4xl sm:text-5xl leading-snug'>AI Connect.</h2>
      <p class='text-muted-foreground max-w-2xl mx-auto mb-8'>Ask compatible AI assistants about your progress and viewing statistics, or let them update your library only when you explicitly grant write permissions.</p>
      <div class='grid sm:grid-cols-2 gap-4 max-w-3xl mx-auto text-left'>
        <div class='bg-neutral-950 border border-neutral-800 rounded-lg p-6'><h3 class='text-white font-bold text-xl mb-2'>Read your anime data</h3><p class='text-muted-foreground text-sm'>Watch history, preferences, lists, personalized stats and spoiler-aware recommendations.</p></div>
        <div class='bg-neutral-950 border border-neutral-800 rounded-lg p-6'><h3 class='text-white font-bold text-xl mb-2'>Optional write access</h3><p class='text-muted-foreground text-sm'>Mark episodes watched, update watchlists or import supported watch history, with your permission.</p></div>
      </div>
      <div class='mt-6'><Button href='/features#ai-connect' size='lg'>AI Connect setup ↗</Button></div>
    </div>
  </div>
  <div class='border-b border-gradient'>
    <div class='my-5 py-16 text-center px-6'><h2 class='w-full font-bold text-white mb-4 mt-2 text-4xl sm:text-5xl leading-snug'>Available on your devices.</h2><p class='text-muted-foreground text-base max-w-2xl mx-auto'>Download native releases where available, or open AniDash Go in your browser.</p></div>
    <div class='flex flex-wrap gap-8 px-5 pb-14 text-white justify-center'><a href='/downloads' aria-label='Windows releases'><WindowsSvg class='size-10' /></a><a href='/downloads' aria-label='macOS releases'><MacOssvg class='size-10' /></a><a href='/watch' aria-label='Linux browser access'><LinuxSvg class='size-10' /></a><a href='/downloads' aria-label='Android APK'><AndroidSvg class='size-10' /></a><a href='/watch' aria-label='iPhone browser access'><IosSvg class='size-10' /></a></div>
  </div>
</div>
<div class='bg-neutral-950 border-t border-gradient'>
  <div class='w-full max-w-screen-xl mx-auto py-16 text-center px-6'><h2 class='w-full font-bold text-white mb-4 text-4xl sm:text-5xl leading-snug'>Ready to get started?</h2><p class='text-muted-foreground text-base mb-6'>Choose the right version of AniDash for your device.</p><div class='flex justify-center flex-wrap gap-4'><Button href='/downloads' class='font-bold text-base' size='lg'>Download AniDash</Button><Button href='/faq' variant='secondary' size='lg'>Questions & answers</Button></div></div>
</div>
<style>
  .glow{background-image:radial-gradient(circle farthest-side,rgba(166,116,219,.13),hsla(0,0%,100%,0))}
  .glow.left-0{transform:translate(-70%,-20%)}.glow.right-0{transform:translate(70%,-60%)}
  .screen{width:min(45%,210px);height:auto;object-fit:contain;border-radius:18px;border:4px solid #26232b;box-shadow:0 20px 50px #0009}
  .side{transform:rotate(-9deg) translate(8px,14px);z-index:1}.center{transform:rotate(6deg) translate(-8px,0);z-index:2}
  @media(max-width:640px){.screenshot-stage{padding-top:0}.screen{width:42%;max-width:170px}.glow{display:none}}
</style>
