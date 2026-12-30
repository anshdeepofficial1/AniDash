import adapter from '@sveltejs/adapter-static'
import { sveltekit } from '@sveltejs/kit/vite'
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte'
import { resolve } from 'node:path'
import { defineConfig } from 'vite'

export default defineConfig({
  resolve: {
    alias: {
      '$lib': resolve(import.meta.dirname, 'src/lib'),
      'lucide-svelte/dist/Icon.svelte': resolve(import.meta.dirname, 'node_modules/lucide-svelte/dist/Icon.svelte')
    }
  },
  plugins: [
    sveltekit({
      adapter: adapter({ strict: true }),
      alias: {
        '$lib': 'src/lib'
      },
      paths: {
        origin: 'https://anidashweb.vercel.app'
      },
      prerender: {
        concurrency: 1,
        crawl: false,
        entries: ['*']
      },
      preprocess: vitePreprocess({}),
      onwarn: (warning, handler) => {
        if (warning.code === 'a11y_media_has_caption') return
        if (warning.code === 'element_invalid_self_closing_tag') return
        handler(warning)
      }
    })
  ],
  build: { sourcemap: false }
})
