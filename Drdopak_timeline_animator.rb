# frozen_string_literal: true

require 'sketchup.rb'
require 'extensions.rb'

module Drdopak
  module TimelineAnimator
    # Имя файла без расширения используется для имени папки
    PLUGIN_ID = File.basename(__FILE__, '.*').freeze
    
    # Путь к корневой папке плагина
    PLUGIN_ROOT = File.join(File.dirname(__FILE__), PLUGIN_ID).freeze

    unless file_loaded?(__FILE__)
      # Создаем объект расширения
      ex = SketchupExtension.new('Timeline Animator', File.join(PLUGIN_ROOT, 'main'))
      
      # Описание расширения
      ex.description = 'Инструмент для анимации динамических компонентов на основе таймлайна и ключевых кадров.'
      ex.version     = '1.0.0'
      ex.copyright   = '© 2026 Drdopak'
      ex.creator     = 'Drdopak'

      # Регистрируем расширение в SketchUp
      Sketchup.register_extension(ex, true)
      
      file_loaded(__FILE__)
    end
  end
end
