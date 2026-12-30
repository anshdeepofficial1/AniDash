<script lang="ts">
  import { onMount } from 'svelte'
  import { Button } from '../button/index.ts'
  import Play from '../icons/Play.svelte'
  let container: HTMLDivElement
  let viewport: HTMLDivElement
  let scale = 1
  let left = 0
  let top = 0
  function followMouse(event: MouseEvent) {
    const rect = container.getBoundingClientRect()
    left = event.clientX - rect.left
    top = event.clientY - rect.top
  }
  onMount(() => {
    const update = () => { scale = viewport.clientWidth / 1280 }
    update()
    const observer = new ResizeObserver(update)
    observer.observe(viewport)
    return () => observer.disconnect()
  })
</script>
<div class='relative play-container group px-5' bind:this={container} on:mousemove={followMouse} style:--left={left+'px'} style:--top={top+'px'} role='presentation'>
  <div class='viewport relative aspect-[2/1] overflow-hidden rounded-t-lg' bind:this={viewport}>
    <iframe src='https://anidashgo.vercel.app/' title='AniDash Go live homepage — non-interactive demonstration' tabindex='-1' inert sandbox='allow-scripts allow-same-origin' referrerpolicy='strict-origin-when-cross-origin' style:transform={'scale('+scale+')'}></iframe>
  </div>
  <div class='overlay-gradient absolute top-0 left-5 right-5 h-full pointer-events-none'></div>
  <Button href='https://anidashgo.vercel.app/' target='_blank' rel='noopener noreferrer' aria-label='Open AniDash Go' variant='ghost' class='left-1/2 top-1/2 group-hover:left-[clamp(40px,var(--left),calc(100%-40px))] group-hover:top-[clamp(40px,var(--top),calc(100%-40px))] absolute backdrop-blur size-10 -translate-x-1/2 -translate-y-1/2 transform-gpu rounded-full z-10 hover:bg-primary/30 no-scale [offset-position:center] group-hover:transition-[background] transition-all shadow group-hover:shadow-none shadow-white px-0'>
    <Play fill='currentColor' size='0.9rem' class='ml-0.5' />
  </Button>
</div>
<style>
  iframe{position:absolute;top:0;left:0;width:1280px;height:720px;max-width:none;border:0;transform-origin:top left;pointer-events:none;user-select:none}
  .overlay-gradient{background:linear-gradient(0deg,#000 15.27%,rgba(0,0,0,.92) 41.28%,rgba(0,0,0,.25) 74.32%);}
</style>
