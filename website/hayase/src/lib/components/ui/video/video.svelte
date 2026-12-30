<script lang='ts'>
  import { onMount } from 'svelte'
  let viewport: HTMLDivElement
  let scale = 0.8
  onMount(() => {
    const update = () => { if (viewport) scale = viewport.clientWidth / 1280 }
    update()
    const observer = new ResizeObserver(update)
    observer.observe(viewport)
    return () => observer.disconnect()
  })
</script>

<div class='relative showcase mx-4 sm:mx-10'>
  <div class='frame'>
    <div class='chrome'><span class='dots'><i></i><i></i><i></i></span><span>anidashgo.vercel.app</span><span>Live preview</span></div>
    <div class='viewport' bind:this={viewport}>
      <iframe src='https://anidashgo.vercel.app/' title='AniDash Go live homepage — non-interactive demonstration' width='1280' height='800' tabindex='-1' inert sandbox='allow-scripts allow-same-origin' referrerpolicy='strict-origin-when-cross-origin' style:transform={'scale('+scale+')'}></iframe>
    </div>
  </div>
  <div class='caption'><span>AniDash Go · Live, non-interactive preview</span><a href='https://anidashgo.vercel.app/' target='_blank' rel='noopener noreferrer'>Open AniDash Go ↗</a></div>
</div>

<style>
  .showcase{isolation:isolate}
  .frame{overflow:hidden;border:1px solid #4b3c58;border-radius:17px;background:#0d0c10;box-shadow:0 0 100px #b270ed20,0 24px 90px #000}
  .chrome{display:grid;grid-template-columns:1fr 1fr 1fr;align-items:center;padding:10px 14px;background:#16131b;color:#b7aebd;font-size:11px;gap:5px}
  .chrome span:nth-child(2){text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.chrome span:last-child{text-align:right}
  .dots{display:flex;gap:5px}.dots i{height:7px;width:7px;border-radius:50%;background:#62566d}
  .viewport{position:relative;aspect-ratio:1280/800;overflow:hidden;background:#090909}
  iframe{position:absolute;top:0;left:0;max-width:none;width:1280px;height:800px;border:0;transform-origin:top left;pointer-events:none;user-select:none}
  .caption{display:flex;justify-content:space-between;gap:12px;color:#a1a1aa;font-size:12px;padding:14px 2px;flex-wrap:wrap}.caption a{color:#eee;text-decoration:underline;text-underline-offset:4px}
</style>
