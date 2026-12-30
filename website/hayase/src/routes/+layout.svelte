<script lang='ts'>
  import '../app.css'
  import '@fontsource-variable/nunito'
  import Footer from '$lib/components/ui/footer/footer.svelte'
  import Navbar from '$lib/components/ui/navbar/navbar.svelte'
</script>
<div class='w-full min-h-screen bg-black relative overflow-x-clip' id='root' data-sveltekit-reload>
  <Navbar />
  <main id="main"><slot /></main>
  <Footer />
</div>
