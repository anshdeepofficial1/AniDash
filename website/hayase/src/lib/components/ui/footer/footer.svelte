<script lang='ts'>
  import Github from '../icons/Github.svelte'
  import Logo from '../icons/Logo.svelte'
</script>

<div class='pb-4 px-2 sm:px-12 font-weight-light text-xs text-muted-foreground sticky top-full w-full flex flex-col items-center border-t border-gradient'>
  <div class='grid grid-cols-12 px-4 sm:px-0 my-4 w-full max-w-screen-xl'>
    <div class='col-span-12 md:col-span-4 pt-4 mb-4 md:text-left'>
      <a href='/' class='inline-flex items-center gap-2 text-white font-semibold' aria-label='AniDash home'>
        <Logo class='h-10 object-contain p-1 text-white' />AniDash
      </a>
      <br />
      © {new Date().getFullYear()}, Anshdeep Singh
      <br />
      AniDash
    </div>
    <div class='col-span-6 sm:col-span-4 md:col-span-3 pt-5 flex md:justify-end'>
      <div class='flex flex-col'>
        <div class='font-semibold mb-3 text-white'>Product</div>
        <a href='/about' target='_blank' class='hover:text-foreground transition-colors'>About</a>
        <a href='/features' class='hover:text-foreground transition-colors'>Features</a>
        <a href='/downloads' class='hover:text-foreground transition-colors'>Download</a>
        <a href='/changelogs' class='hover:text-foreground transition-colors'>Changelog</a>
      </div>
    </div>
    <div class='col-span-6 sm:col-span-4 md:col-span-3 pt-5 flex md:justify-end'>
      <div class='flex flex-col'>
        <div class='font-semibold mb-3 text-white'>Resources</div>
        <a href='/faq' class='hover:text-foreground transition-colors'>FAQ</a>
        <a href='/about' class='hover:text-foreground transition-colors'>Contact</a>
        <a href='/terms' class='hover:text-foreground transition-colors'>Terms of use</a>
        <a href='/privacy' class='hover:text-foreground transition-colors'>Privacy policy</a>
      </div>
    </div>
    <div class='col-span-12 sm:col-span-4 md:col-span-2 pt-5 flex md:justify-end'>
      <div>
        <div class='font-semibold mb-3 text-white'>Social</div>
        <a href='https://github.com/anshdeepofficial1/AniDash' target='_blank'><Github class='size-4 inline hover:text-foreground transition-colors' /></a>
      </div>
    </div>
    <div class='col-span-12 pt-5 flex flex-wrap gap-5'><a href='/watch'>AniDash Go</a><a href='/screens'>Screenshots</a><a href='/platforms'>Platforms</a><a href='/legal'>Legal</a><a href='/media-policy'>Media policy</a><a href='/hayase-license.txt'>Website license</a></div>
    <div class='italic col-span-12 pt-5'>
      AniDash does not host media. Availability depends on external services and applicable rights.
    </div>
  </div>
</div>
