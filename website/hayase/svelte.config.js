import adapter from '@sveltejs/adapter-static'
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte'

/** @type {import('@sveltejs/kit').Config} */
const config = {
  // @ts-expect-error no typedef for this
  onwarn: (warning, handler) => {
    if (warning.code === 'a11y_media_has_caption') return
    if (warning.code === 'element_invalid_self_closing_tag') return
    handler(warning)
  },
  preprocess: vitePreprocess({}),
  kit: {
    adapter: adapter({ strict: true }),
    prerender: {
      concurrency: 1,
      crawl: false,
      entries: ['*'],
      origin: 'https://anidashweb.vercel.app'
    },
    alias: {
      'lucide-svelte/dist/Icon.svelte': './node_modules/lucide-svelte/dist/Icon.svelte'
    }
  }
}

export default config
