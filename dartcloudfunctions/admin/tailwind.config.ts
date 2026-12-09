// tailwind.config.ts
import type { Config } from 'tailwindcss'

const config: Config = {
  content: [
    './components/**/*.{vue,js,ts}',
    './layouts/**/*.vue',
    './pages/**/*.vue',
    './app.vue',
    './plugins/**/*.{js,ts}',
    './nuxt.config.{js,ts}',
  ],
  theme: {
    extend: {
      fontFamily: {
        satoshi: ['Satoshi', 'sans-serif'],
      },
      letterSpacing: {
        tightest: '-0.17px',
      },
      lineHeight: {
        snugger: '18px',
      },
      fontSize: {
        baseCustom: ['16px', {
          lineHeight: '18px',
          letterSpacing: '-0.17px',
        }],
      },
    },
  },
  plugins: [],
}

export default config
