<script lang='ts'>
  import Logo from '../icons/Logo.svelte'
  import Github from '../icons/Github.svelte'
  import Heart from 'lucide-svelte/icons/heart'
</script>
<header class='sticky top-0 flex h-16 items-center justify-center px-5 sm:px-12 backdrop-blur border-b border-gradient z-40'>
  <nav class='flex-row gap-8 max-sm:gap-4 text-xs font-medium flex items-center w-full max-w-screen-xl' aria-label='Main navigation'>
    <a href='/' class='flex items-center gap-2 text-lg font-semibold md:text-base' aria-label='AniDash home'><Logo class='h-10 object-contain p-1 text-white' /><span>AniDash</span></a>
    <a href='/#anidash-go' class='text-muted-foreground hover:text-foreground transition-colors ml-auto max-sm:hidden'>AniDash Go</a>
    <a href='/faq' class='text-muted-foreground hover:text-foreground transition-colors max-sm:hidden'>FAQ</a>
    <a href='/features' class='text-muted-foreground hover:text-foreground transition-colors max-sm:ml-auto'>Features</a>
    <a href='/downloads' class='text-muted-foreground hover:text-foreground transition-colors'>Download</a>
    <a href='https://github.com/anshdeepofficial1/AniDash' target='_blank' rel='noopener noreferrer' aria-label='GitHub'><Github class='size-4 inline text-muted-foreground hover:text-foreground transition-colors' /></a>
    <a href='/about' class='text-[#fa68b6] select:text-[#fa68b6] max-sm:hidden' aria-label='About AniDash'><Heart size={18} fill='currentColor' class='drop-shadow-[0_0_1rem_#fa68b6] animate-[hearbeat_1s_ease-in-out_infinite_alternate]' /></a>
  </nav>
</header>
