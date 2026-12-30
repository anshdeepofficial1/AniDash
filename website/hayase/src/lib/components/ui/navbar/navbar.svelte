<script lang='ts'>
  import Logo from '../icons/Logo.svelte'
  import Github from '../icons/Github.svelte'
</script>
<header class='sticky top-0 flex h-16 items-center justify-center px-5 sm:px-12 backdrop-blur border-b border-gradient z-30 bg-black/80'>
  <nav class='flex-row gap-4 sm:gap-8 text-sm font-medium flex items-center w-full max-w-screen-xl' aria-label='Main navigation'>
    <a href='/' class='flex items-center gap-2 text-lg font-semibold md:text-base shrink-0'><Logo class='h-10 w-10 object-contain p-1' /><span>AniDash</span></a>
    <a href='/features' class='text-muted-foreground hover:text-white transition-colors ml-auto hidden sm:block'>Features</a>
    <a href='/watch' class='text-muted-foreground hover:text-white transition-colors hidden sm:block'>Web app</a>
    <a href='/changelogs' class='text-muted-foreground hover:text-white transition-colors hidden md:block'>Releases</a>
    <a href='/downloads' class='text-xs sm:text-sm font-bold rounded-md px-3 py-2 bg-white text-black ml-auto sm:ml-0'>Download</a>
    <a href='https://github.com/anshdeepofficial1/AniDash' target='_blank' rel='noopener noreferrer' aria-label='Source on GitHub'><Github class='size-5 inline text-muted-foreground hover:text-white' /></a>
    <details class='sm:hidden relative'><summary aria-label='Navigation'>Menu</summary><div class='absolute top-8 right-0 w-40 bg-neutral-900 border border-neutral-700 rounded-lg p-3 grid gap-3'><a href='/features'>Features</a><a href='/watch'>Web app</a><a href='/screens'>Screenshots</a><a href='/changelogs'>Releases</a><a href='/faq'>FAQ</a></div></details>
  </nav>
</header>
