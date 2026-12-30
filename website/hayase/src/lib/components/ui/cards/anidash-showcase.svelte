<script lang='ts'>
 const screens = ['home','discover','library','manga','downloads']
</script>
<div class='pb-2 relative inline-flex flex-row skew-3d h-[480px] gap-5 pointer-events-none' aria-label='AniDash native application screenshots'>
  <div class='inline-flex flex-col gap-5 -mt-[260px]'>
    {#each screens.slice(0,3) as screen}<img src={'/assets/screenshots/'+screen+'.jpg'} alt={'AniDash '+screen} class='w-[9.5rem] rounded-lg shadow-lg' loading='lazy' />{/each}
  </div>
  <div class='inline-flex flex-col gap-5 -mt-[140px]'>
    {#each screens.slice(2) as screen}<img src={'/assets/screenshots/'+screen+'.jpg'} alt={'AniDash '+screen} class='w-[9.5rem] rounded-lg shadow-lg' loading='lazy' />{/each}
  </div>
</div>
<style>.skew-3d{transform:matrix(1,0,-.05,1,0,0)}</style>
