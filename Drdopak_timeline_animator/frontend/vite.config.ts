import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  // ВАЖНО: base: './' заставляет Vite использовать относительные пути 
  // в index.html (вида src="./assets/file.js"). Без этого SketchUp 
  // не сможет загрузить локальные JS/CSS файлы, так как пути от корня (/) 
  // в file:// протоколе ведут на корень диска C:.
  base: './',

  build: {
    // ВАЖНО: Мы направляем сборку прямо в папку 'ui' рядом с 'main.rb'
    outDir: '../ui',
    emptyOutDir: true, // Очищать папку перед каждой новой сборкой
  }
})
