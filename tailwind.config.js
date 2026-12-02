/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  darkMode: 'class',
  theme: {
    extend: {
      colors: {
        // Sampled from the official Lariken admission form.
        plum: {
          DEFAULT: '#3C0830',
          light: '#5A1446',
          dark: '#2A0622',
        },
        gold: {
          DEFAULT: '#FCC410',
          light: '#FFE066',
          dark: '#D9A400',
        },
        maroon: '#8B1A2B',
        lilac: '#F4EDF3',
      },
      fontFamily: {
        sans: ['Inter', 'system-ui', 'Segoe UI', 'sans-serif'],
      },
    },
  },
  plugins: [],
};
