<script lang='ts'>
  import { Button } from '../button/index.ts'
</script>

<div class='flex relative justify-center items-center hero h-[60vh] flex-col'>
  <div class='absolute ghost text-nowrap font-molot text-[18rem] text-black pointer-events-none' data-nosnippet>
    ANIDASH ANIDASH ANIDASH ANIDASH ANIDASH ANIDASH ANIDASH ANIDASH ANIDASH
  </div>
  <div class='h-50'></div>
  <div class='relative text-center text-white font-bold text-5xl leading-snug max-sm:text-3xl px-5'>
    Discover, watch and track anime,<br /> all in one place.
  </div>
  <p class='relative mt-4 max-w-2xl text-center text-sm font-medium text-muted-foreground px-6'>
    AniDash is your anime companion. Discover your next series, track your progress, read manga and sync your library across supported devices.
  </p>
  <div class='relative pt-5 h-10 flex gap-10 max-sm:gap-4'>
    <Button href='/downloads' class='font-bold text-lg' size='lg'>Download</Button>
    <Button href='#about' variant='secondary' class='font-bold text-lg' size='lg'>
      Learn More
    </Button>
  </div>
</div>

<style>
  @media(max-width:640px){.hero{min-height:340px;height:55vh}.ghost{font-size:10rem}}
  .ghost {
    text-shadow:
    0.4px 0.4px 0 #3a3a3a,
    -0.4px 0.4px 0 #3a3a3a,
    -0.4px -0.4px 0 #3a3a3a,
    0.4px -0.4px 0 #3a3a3a;
  }
</style>
