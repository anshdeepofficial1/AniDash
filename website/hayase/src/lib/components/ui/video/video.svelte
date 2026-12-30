<script lang="ts">
  import { Button } from '../button/index.ts'
  import Play from '../icons/Play.svelte'
  let container: HTMLDivElement
  let left = 0
  let top = 0
  function followMouse(event: MouseEvent) {
    const rect = container.getBoundingClientRect()
    left = event.clientX - rect.left
    top = event.clientY - rect.top
  }
</script>
<div class='relative play-container group px-5' bind:this={container} on:mousemove={followMouse} style:--left={left+'px'} style:--top={top+'px'} role='presentation'>
  <div class='viewport relative aspect-[2/1] overflow-hidden rounded-t-lg'>
    <div class='showcase-screens' aria-label='AniDash native app screenshots'>
      {#each ['manga','discover','home','library','downloads'] as screen, i}
        <img src={'/assets/screenshots/'+screen+'.jpg'} alt={'AniDash '+screen+' screen'} class:central={i===2} class:outer={i===0||i===4} loading='eager' />
      {/each}
    </div>
  </div>
  <div class='overlay-gradient absolute top-0 left-5 right-5 h-full pointer-events-none'></div>
  <Button href='https://anidashgo.vercel.app/' target='_blank' rel='noopener noreferrer' aria-label='Open AniDash Go' variant='ghost' class='left-1/2 top-1/2 group-hover:left-[clamp(40px,var(--left),calc(100%-40px))] group-hover:top-[clamp(40px,var(--top),calc(100%-40px))] absolute backdrop-blur size-10 -translate-x-1/2 -translate-y-1/2 transform-gpu rounded-full z-10 hover:bg-primary/30 no-scale [offset-position:center] group-hover:transition-[background] transition-all shadow group-hover:shadow-none shadow-white px-0'>
    <Play fill='currentColor' size='0.9rem' class='ml-0.5' />
  </Button>
</div>
<style>
  .viewport{background:radial-gradient(ellipse at center,#28232d,#080808 70%)}
  .showcase-screens{display:flex;height:100%;width:100%;justify-content:center;align-items:flex-start;gap:1.2%;padding:1.5% 2%;overflow:hidden;pointer-events:none}
  .showcase-screens img{width:18%;height:auto;border-radius:10px;border:2px solid #292929;box-shadow:0 12px 45px #000;transform:translateY(5%)}
  .showcase-screens img.central{width:20%;transform:translateY(0)}
  .showcase-screens img.outer{transform:translateY(12%);opacity:.85}
  @media(max-width:640px){.showcase-screens img{width:25%;border-radius:5px}.showcase-screens img.central{width:28%}.showcase-screens img.outer{display:none}}
  .overlay-gradient{background:linear-gradient(0deg,#000 15.27%,rgba(0,0,0,.92) 41.28%,rgba(0,0,0,.12) 74.32%);}
</style>
