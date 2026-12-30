<script lang='ts'>
  import { Button } from '../button/index.ts'
</script>

<div class='flex relative justify-center items-center hero flex-col px-6'>
  <div class='absolute ghost text-nowrap text-black pointer-events-none' aria-hidden='true' data-nosnippet>
    ANIDASH ANIDASH ANIDASH
  </div>
  <h1 class='relative text-center text-white font-bold leading-tight max-w-4xl'>
    Your anime.<br />One place for it all.
  </h1>
  <p class='relative mt-4 max-w-2xl text-center text-base font-medium text-muted-foreground'>
    Discover anime, track every episode, read manga and continue where you left off. Independent, open-source and built for anime fans.
  </p>
  <div class='relative pt-6 flex flex-wrap justify-center gap-4'>
    <Button href='/downloads' class='font-bold text-base' size='lg'>Download AniDash</Button>
    <Button href='#about' variant='secondary' class='font-bold text-base' size='lg'>Learn More</Button>
  </div>
</div>

<style>
  .hero{min-height:460px;padding-block:100px 64px;overflow:hidden;isolation:isolate}
  .hero h1{font-size:clamp(2.6rem,6vw,5rem);letter-spacing:-.055em}
  .ghost{font-family:molotregular,Impact,'Arial Black',system-ui,sans-serif;font-size:clamp(8rem,21vw,20rem);font-weight:1000;letter-spacing:-.045em;line-height:1;text-shadow:.6px .6px 0 #3b3345,-.6px .6px 0 #3b3345,.6px -.6px 0 #3b3345,-.6px -.6px 0 #3b3345;opacity:.72}
  @media(max-width:640px){.hero{min-height:340px;padding-top:60px;padding-bottom:44px}.ghost{font-size:11rem}}
</style>
