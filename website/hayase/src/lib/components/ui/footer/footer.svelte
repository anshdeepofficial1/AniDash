<script lang='ts'>
  import Github from '../icons/Github.svelte'
  import Logo from '../icons/Logo.svelte'
</script>
<footer class='pb-6 px-2 sm:px-12 text-xs text-muted-foreground w-full flex flex-col items-center border-t border-gradient'>
  <div class='grid grid-cols-12 px-4 sm:px-0 my-4 w-full max-w-screen-xl gap-y-4'>
    <div class='col-span-12 md:col-span-4 pt-4'>
      <a href='/' class='inline-flex items-center gap-2 text-white font-bold text-base'><Logo class='h-10 w-10 object-contain' />AniDash</a>
      <p class='mt-3'>Independent anime companion by Anshdeep Singh.</p>
    </div>
    <div class='col-span-6 md:col-span-3 pt-5 flex md:justify-end'><div class='flex flex-col gap-2'><div class='font-semibold mb-1 text-white'>Product</div><a href='/features'>Features</a><a href='/downloads'>Download</a><a href='/watch'>AniDash Go</a><a href='/screens'>Screenshots</a><a href='/platforms'>Platforms</a><a href='/changelogs'>Releases</a></div></div>
    <div class='col-span-6 md:col-span-3 pt-5 flex md:justify-end'><div class='flex flex-col gap-2'><div class='font-semibold mb-1 text-white'>Resources</div><a href='/faq'>FAQ</a><a href='/about'>About</a><a href='/legal'>Legal</a><a href='/terms'>Terms of use</a><a href='/privacy'>Privacy policy</a><a href='/media-policy'>Media policy</a></div></div>
    <div class='col-span-12 md:col-span-2 pt-5 flex md:justify-end'><div class='flex flex-col gap-2'><div class='font-semibold mb-1 text-white'>Source</div><a href='https://github.com/anshdeepofficial1/AniDash' target='_blank' rel='noopener noreferrer'><Github class='size-4 inline mr-1' /> GitHub</a><a href='https://github.com/anshdeepofficial1/AniDash/issues'>Report a bug</a><a href='/hayase-license.txt'>Website license</a></div></div>
    <div class='italic col-span-12 pt-4'>AniDash does not host media. Availability and playback depend on external services and applicable rights.</div>
    <div class='col-span-12 text-neutral-500'>Website adapted from <a class='underline' href='https://github.com/hayase-app/website'>Hayase</a>, under its original license and permission indicated by the AniDash project owner.</div>
  </div>
</footer>
