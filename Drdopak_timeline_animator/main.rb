# frozen_string_literal: true

require 'sketchup.rb'
require 'json'

module Drdopak
  module TimelineAnimator
    class SelectionObserver < Sketchup::SelectionObserver
      def onSelectionBulkChange(selection)
        App.update_ui_with_selection(selection)
      end
    end

    class HighlightTool
      attr_accessor :highlighted_entity, :parent_entity

      def initialize
        @highlighted_entity = nil
        @parent_entity = nil
      end

      def activate
        Sketchup.active_model.active_view.invalidate
      end

      def deactivate(view)
        view.invalidate
      end

      def draw(view)
        return unless @highlighted_entity && @highlighted_entity.valid?
        
        model = Sketchup.active_model
        
        # Определяем матрицу трансформации из пространства родителя в глобальное
        trans = model.edit_transform
        if @highlighted_entity != @parent_entity && @parent_entity && @parent_entity.valid?
          trans = trans * @parent_entity.transformation
        end
        
        bbox = @highlighted_entity.bounds
        corners = (0..7).map { |i| bbox.corner(i) }
        
        # Переводим все углы в глобальные координаты
        corners.map! { |pt| pt.transform(trans) }
        
        # Цвет подсветки - Неоновый синий
        view.drawing_color = [0, 120, 255, 255]
        view.line_width = 3
        view.line_stipple = "" # сплошная
        
        # Массив ребер (парами точек для GL_LINES)
        lines = [
          corners[0], corners[1], corners[1], corners[3], corners[3], corners[2], corners[2], corners[0], # Низ
          corners[4], corners[5], corners[5], corners[7], corners[7], corners[6], corners[6], corners[4], # Верх
          corners[0], corners[4], corners[1], corners[5], corners[2], corners[6], corners[3], corners[7]  # Вертикали
        ]
        
        view.draw(GL_LINES, lines)
        
        # Полупрозрачная заливка граней
        view.drawing_color = [0, 120, 255, 30]
        
        view.draw(GL_QUADS, [corners[0], corners[1], corners[3], corners[2]]) # Низ
        view.draw(GL_QUADS, [corners[4], corners[5], corners[7], corners[6]]) # Верх
        view.draw(GL_QUADS, [corners[0], corners[1], corners[5], corners[4]]) # Перед
        view.draw(GL_QUADS, [corners[2], corners[3], corners[7], corners[6]]) # Зад
        view.draw(GL_QUADS, [corners[0], corners[2], corners[6], corners[4]]) # Лево
        view.draw(GL_QUADS, [corners[1], corners[3], corners[7], corners[5]]) # Право
      end

      def onCancel(reason, view)
        if reason == 0 # Esc
          @highlighted_entity = nil
          @parent_entity = nil
          Sketchup.active_model.tools.pop_tool if Sketchup.active_model.tools.active_tool_id == self.tool_id
        end
      end
    end

    class TimelineAnimation
      def initialize(total_frames = 200)
        @frame = App.current_frame
        @total_frames = total_frames
        @fps = 30.0
        @frame_interval = 1.0 / @fps
        @last_time = Time.now
      end

      def nextFrame(view)
        now = Time.now
        if now - @last_time >= @frame_interval
          @frame += 1
          @frame = 0 if @frame > @total_frames
          App.set_frame_internal(@frame)
          @last_time = now
        end
        view.invalidate
        true
      end
    end

    module App
      @dialog = nil
      @selection_observer = nil
      @highlight_tool = HighlightTool.new
      @active_scenario_id = 'default'
      @is_playing = false
      @current_frame = 0

      def self.active_scenario_id; @active_scenario_id; end
      def self.current_frame; @current_frame; end

      def self.get_dict_name(scenario_id = nil)
        scenario_id ||= @active_scenario_id
        "Drdopak_Timeline_#{scenario_id}"
      end

      def self.show_dialog
        if @dialog && @dialog.visible?
          @dialog.bring_to_front
          return
        end

        options = {
          dialog_title: "Timeline Animator",
          preferences_key: "Drdopak_TimelineAnimator_Prefs",
          scrollable: false,
          resizable: true,
          width: 1000,
          height: 600,
          style: UI::HtmlDialog::STYLE_DIALOG
        }

        @dialog = UI::HtmlDialog.new(options)
        html_file = File.join(PLUGIN_ROOT, 'ui', 'index.html')
        
        if File.exist?(html_file)
          html_content = File.read(html_file)
          # Заменяем относительные пути на абсолютные file:///...
          base_url = "file:///" + File.dirname(html_file).gsub("\\", "/") + "/"
          html_content.gsub!('src="./', "src=\"#{base_url}")
          html_content.gsub!('href="./', "href=\"#{base_url}")
          @dialog.set_html(html_content)
        else
          @dialog.set_html("<h2>UI not found!</h2>")
        end

        # --- CALLBACKS ---
        
        @dialog.add_action_callback("ui_ready") do |action_context|
          # Загружаем сценарии из модели
          scenarios_json = Sketchup.active_model.get_attribute('Drdopak_Timeline_Meta', 'scenarios', '[{"id":"default","name":"Сценарий 1"}]')
          @active_scenario_id = Sketchup.active_model.get_attribute('Drdopak_Timeline_Meta', 'active_scenario_id', 'default')
          @dialog.execute_script("window.receiveScenarios(#{scenarios_json}, '#{@active_scenario_id}');")
          @dialog.execute_script("window.onPlaybackStateChanged(#{@is_playing}, #{@current_frame});")
          
          update_ui_with_selection(Sketchup.active_model.selection)
        end

        @dialog.add_action_callback("save_scenarios") do |action_context, scenarios_json|
          Sketchup.active_model.set_attribute('Drdopak_Timeline_Meta', 'scenarios', scenarios_json)
        end

        @dialog.add_action_callback("set_active_scenario") do |action_context, scenario_id|
          set_active_scenario(scenario_id)
        end

        @dialog.add_action_callback("toggle_playback") do |action_context|
          toggle_playback
        end

        @dialog.add_action_callback("stop_playback") do |action_context|
          stop_playback
        end

        @dialog.add_action_callback("delete_scenario_data") do |action_context, scenario_id|
          dict_name = get_dict_name(scenario_id)
          
          Sketchup.active_model.start_operation("Delete Scenario Data", true)
          
          # Удаляем словари из всех определений
          Sketchup.active_model.definitions.each do |definition|
            definition.entities.each do |entity|
              if entity.respond_to?(:delete_attribute)
                entity.delete_attribute(dict_name)
              end
            end
          end
          
          # Удаляем словари из корневых сущностей
          Sketchup.active_model.entities.each do |entity|
            if entity.respond_to?(:delete_attribute)
              entity.delete_attribute(dict_name)
            end
          end
          
          Sketchup.active_model.commit_operation
        end

        # ПОДСВЕТКА ПРИ НАВЕДЕНИИ
        @dialog.add_action_callback("highlight_entity") do |action_context, entity_id, parent_id|
          model = Sketchup.active_model
          
          if entity_id.nil? || entity_id.to_s.empty?
            # Очищаем подсветку
            @highlight_tool.highlighted_entity = nil
            @highlight_tool.parent_entity = nil
            
            # Безопасно извлекаем инструмент из стека
            if model.tools.active_tool_id == @highlight_tool.tool_id
              model.tools.pop_tool
            end
            
            model.active_view.invalidate
            next
          end

          entity = model.find_entity_by_persistent_id(entity_id.to_i)
          
          parent = nil
          if parent_id && !parent_id.to_s.empty?
            parent = model.find_entity_by_persistent_id(parent_id.to_i)
          end

          if entity && entity.valid?
            @highlight_tool.highlighted_entity = entity
            @highlight_tool.parent_entity = parent
            
            # Пушим инструмент, если он еще не активен
            if model.tools.active_tool_id != @highlight_tool.tool_id
              model.tools.push_tool(@highlight_tool)
            else
              model.active_view.invalidate
            end
          end
        end

        # ВЫБОР ПРИ КЛИКЕ
        @dialog.add_action_callback("select_entity") do |action_context, entity_id, parent_id|
          model = Sketchup.active_model
          entity = model.find_entity_by_persistent_id(entity_id.to_i)
          
          next unless entity && entity.valid?
          
          parent = nil
          if parent_id && !parent_id.to_s.empty?
            parent = model.find_entity_by_persistent_id(parent_id.to_i)
          end

          if parent && parent.valid?
            # Режим выбора дочернего компонента внутри родительского
            current_path = model.active_path || []
            
            # Если мы еще не внутри родителя, заходим в него
            unless current_path.last == parent
              begin
                # Заходим на уровень глубже, добавляя родителя к пути
                model.active_path = current_path + [parent]
              rescue => e
                puts "Error entering group/component: #{e.message}"
              end
            end
            
            # Выбираем дочерний элемент
            begin
              model.selection.clear
              model.selection.add(entity)
            rescue => e
              puts "Error selecting child entity: #{e.message}"
            end
          else
            # Режим выбора корневого (родительского) компонента в текущем контексте
            begin
              model.selection.clear
              model.selection.add(entity)
            rescue => e
              puts "Error selecting parent entity: #{e.message}"
            end
          end
        end

        # ЗАПИСЬ КЛЮЧА
        @dialog.add_action_callback("record_keyframe") do |action_context, frame, scenario_id|
          frame = frame.to_i
          dict_name = get_dict_name(scenario_id)
          selection = Sketchup.active_model.selection
          
          if selection.empty?
            UI.messagebox("Пожалуйста, выделите компонент в SketchUp, чтобы записать ключ!")
            next
          end

          Sketchup.active_model.start_operation("Record Keyframe", true)
          
          selection.each do |entity|
            if entity.is_a?(Sketchup::ComponentInstance) || entity.is_a?(Sketchup::Group)
              entity.set_attribute(dict_name, "frame_#{frame}", entity.transformation.to_a)
              
              entity.definition.entities.each do |ent|
                 if ent.is_a?(Sketchup::ComponentInstance) || ent.is_a?(Sketchup::Group)
                    ent.set_attribute(dict_name, "frame_#{frame}", ent.transformation.to_a)
                 end
              end
            end
          end
          
          Sketchup.active_model.commit_operation
          
          # Принудительно обновляем UI
          update_ui_with_selection(selection)
        end

        # УДАЛЕНИЕ КОНКРЕТНОГО КЛЮЧА
        @dialog.add_action_callback("delete_keyframe") do |action_context, entity_id, frame, scenario_id|
          frame = frame.to_i
          dict_name = get_dict_name(scenario_id)
          result = UI.messagebox("Удалить ключевой кадр #{frame}?", MB_YESNO)
          next if result != IDYES
          
          entity = Sketchup.active_model.find_entity_by_persistent_id(entity_id.to_i)
          if entity
            dict = entity.attribute_dictionary(dict_name, false)
            if dict
              dict.delete_key("frame_#{frame}")
            end
          end
          update_ui_with_selection(Sketchup.active_model.selection)
        end

        # ПЕРЕМЕЩЕНИЕ КЛЮЧА
        @dialog.add_action_callback("move_keyframe") do |action_context, entity_id, old_frame, new_frame, scenario_id|
          old_frame = old_frame.to_i
          new_frame = new_frame.to_i
          dict_name = get_dict_name(scenario_id)
          
          entity = Sketchup.active_model.find_entity_by_persistent_id(entity_id.to_i)
          if entity && old_frame != new_frame
            dict = entity.attribute_dictionary(dict_name, false)
            if dict && dict["frame_#{old_frame}"]
              transform_data = dict["frame_#{old_frame}"]
              
              Sketchup.active_model.start_operation("Move Keyframe", true)
              # Копируем в новый кадр
              entity.set_attribute(dict_name, "frame_#{new_frame}", transform_data)
              # Удаляем старый кадр
              dict.delete_key("frame_#{old_frame}")
              Sketchup.active_model.commit_operation
            end
          end
          update_ui_with_selection(Sketchup.active_model.selection)
        end

        # ОЧИСТКА ВСЕХ КЛЮЧЕЙ С ВЫДЕЛЕННЫХ
        @dialog.add_action_callback("clear_all_keyframes") do |action_context, scenario_id|
          result = UI.messagebox("Удалить ВСЕ ключи с выделенных объектов?", MB_YESNO)
          next if result != IDYES
          
          dict_name = get_dict_name(scenario_id)
          selection = Sketchup.active_model.selection
          Sketchup.active_model.start_operation("Clear Keyframes", true)
          selection.each do |entity|
            if entity.is_a?(Sketchup::ComponentInstance) || entity.is_a?(Sketchup::Group)
              entity.delete_attribute(dict_name)
              entity.definition.entities.each do |ent|
                 if ent.is_a?(Sketchup::ComponentInstance) || ent.is_a?(Sketchup::Group)
                    ent.delete_attribute(dict_name)
                 end
              end
            end
          end
          Sketchup.active_model.commit_operation
          update_ui_with_selection(selection)
        end

        # ИНТЕРПОЛЯЦИЯ (АНИМАЦИЯ ПРИ ПЕРЕМЕЩЕНИИ ПОЛЗУНКА)
        @dialog.add_action_callback("seek_frame") do |action_context, frame, scenario_id|
          set_frame_internal(frame)
        end

        @dialog.set_on_closed do
          @dialog = nil
          remove_observers
          
          # Сбрасываем и деактивируем подсветку при закрытии окна
          if @highlight_tool
            @highlight_tool.highlighted_entity = nil
            @highlight_tool.parent_entity = nil
            
            # Безопасно извлекаем инструмент, если он остался активным
            if Sketchup.active_model && Sketchup.active_model.tools.active_tool_id == @highlight_tool.tool_id
              Sketchup.active_model.tools.pop_tool
            end
            
            # Заставляем обновить вьюпорт, чтобы убрать остатки графики
            Sketchup.active_model.active_view.invalidate if Sketchup.active_model
          end
        end

        @dialog.show
        attach_observers
      end

      def self.attach_observers
        unless @selection_observer
          @selection_observer = SelectionObserver.new
          Sketchup.active_model.selection.add_observer(@selection_observer)
        end
      end

      def self.remove_observers
        if @selection_observer && Sketchup.active_model
          Sketchup.active_model.selection.remove_observer(@selection_observer)
          @selection_observer = nil
        end
      end

      def self.get_keyframes(entity)
        dict = entity.attribute_dictionary(get_dict_name, false)
        return [] unless dict
        frames = []
        dict.each_key do |key|
          if key =~ /^frame_(\d+)$/
            frames << $1.to_i
          end
        end
        frames.sort
      end

      def self.update_ui_with_selection(selection)
        return unless @dialog && @dialog.visible?

        data = []
        
        unless selection.empty?
          entity = selection.first
          if entity.is_a?(Sketchup::ComponentInstance) || entity.is_a?(Sketchup::Group)
            data << {
              id: entity.persistent_id.to_s,
              name: entity.name.empty? ? entity.definition.name : entity.name,
              type: entity.is_a?(Sketchup::Group) ? 'Group' : 'Component',
              keyframes: get_keyframes(entity)
            }
            
            entity.definition.entities.each do |ent|
              if ent.is_a?(Sketchup::ComponentInstance) || ent.is_a?(Sketchup::Group)
                data << {
                  id: ent.persistent_id.to_s,
                  name: ent.name.empty? ? ent.definition.name : ent.name,
                  type: ent.is_a?(Sketchup::Group) ? 'Group' : 'Component',
                  parent_id: entity.persistent_id.to_s,
                  keyframes: get_keyframes(ent)
                }
              end
            end
          end
        end

        js_code = "window.receiveSketchUpData(#{data.to_json});"
        @dialog.execute_script(js_code)
      end

      def self.seek_frame(frame, scenario_id = nil)
        frame = frame.to_i
        dict_name = get_dict_name(scenario_id)
        
        entities_to_animate = []
        Sketchup.active_model.entities.each do |ent|
          if ent.is_a?(Sketchup::ComponentInstance) || ent.is_a?(Sketchup::Group)
            entities_to_animate << ent if ent.attribute_dictionary(dict_name, false)
            
            ent.definition.entities.each do |child|
              if child.is_a?(Sketchup::ComponentInstance) || child.is_a?(Sketchup::Group)
                entities_to_animate << child if child.attribute_dictionary(dict_name, false)
              end
            end
          end
        end
        
        entities_to_animate.uniq!
        
        entities_to_animate.each do |entity|
          dict = entity.attribute_dictionary(dict_name, false)
          next unless dict
          
          keyframes = {}
          dict.each_pair do |key, value|
            if key =~ /^frame_(\d+)$/
              kf_frame = $1.to_i
              keyframes[kf_frame] = Geom::Transformation.new(value)
            end
          end
          
          next if keyframes.empty?
          sorted_frames = keyframes.keys.sort
          
          if sorted_frames.length == 1
             entity.transformation = keyframes[sorted_frames.first]
          elsif frame <= sorted_frames.first
             entity.transformation = keyframes[sorted_frames.first]
          elsif frame >= sorted_frames.last
             entity.transformation = keyframes[sorted_frames.last]
          else
             prev_f = sorted_frames.select { |f| f <= frame }.last
             next_f = sorted_frames.select { |f| f >= frame }.first
             
             if prev_f == next_f
               entity.transformation = keyframes[prev_f]
             else
               t = (frame - prev_f).to_f / (next_f - prev_f).to_f
               entity.transformation = Geom::Transformation.interpolate(keyframes[prev_f], keyframes[next_f], t)
             end
          end
        end
      end

      def self.set_frame_internal(frame)
        @current_frame = frame
        seek_frame(frame, @active_scenario_id)
        
        if @dialog && @dialog.visible?
          @dialog.execute_script("window.onFrameUpdated(#{frame});")
        end
      end

      def self.toggle_playback
        if @is_playing
          Sketchup.active_model.active_view.animation = nil
          @is_playing = false
        else
          @is_playing = true
          Sketchup.active_model.active_view.animation = TimelineAnimation.new(200)
        end
        
        if @dialog && @dialog.visible?
          @dialog.execute_script("window.onPlaybackStateChanged(#{@is_playing}, #{@current_frame});")
        end
      end

      def self.stop_playback
        Sketchup.active_model.active_view.animation = nil
        @is_playing = false
        set_frame_internal(0)
        
        if @dialog && @dialog.visible?
          @dialog.execute_script("window.onPlaybackStateChanged(#{@is_playing}, 0);")
        end
      end

      def self.set_active_scenario(scenario_id)
        @active_scenario_id = scenario_id.to_s
        Sketchup.active_model.set_attribute('Drdopak_Timeline_Meta', 'active_scenario_id', @active_scenario_id)
        
        stop_playback
        
        if @dialog && @dialog.visible?
          @dialog.execute_script("window.onActiveScenarioChanged('#{@active_scenario_id}');")
          update_ui_with_selection(Sketchup.active_model.selection)
        else
          set_frame_internal(0)
        end
      end

      def self.select_scenario
        scenarios_json = Sketchup.active_model.get_attribute('Drdopak_Timeline_Meta', 'scenarios', '[{"id":"default","name":"Сценарий 1"}]')
        
        begin
          scenarios = JSON.parse(scenarios_json)
        rescue
          scenarios = [{"id" => "default", "name" => "Сценарий 1"}]
        end
        
        names = scenarios.map { |s| s['name'] }
        current = scenarios.find { |s| s['id'] == @active_scenario_id }
        current_name = current ? current['name'] : (names.first || "")

        prompts = ["Сценарий: "]
        defaults = [current_name]
        list = [names.join("|")]

        results = UI.inputbox(prompts, defaults, list, "Выбрать сценарий")
        if results
          selected_name = results[0]
          selected_scen = scenarios.find { |s| s['name'] == selected_name }
          if selected_scen
            set_active_scenario(selected_scen['id'])
          end
        end
      end

      unless file_loaded?(__FILE__)
        menu = UI.menu('Plugins')
        menu.add_item('Timeline Animator') { show_dialog }
        
        toolbar = UI::Toolbar.new("Timeline Animator")
        icon_dir = File.join(PLUGIN_ROOT, 'icons')

        cmd_show = UI::Command.new("Show Timeline Animator") {
          show_dialog
        }
        cmd_show.small_icon = File.join(icon_dir, "timeline_icon.svg")
        cmd_show.large_icon = File.join(icon_dir, "timeline_icon.svg")
        cmd_show.tooltip = "Открыть Timeline Animator"
        cmd_show.status_bar_text = "Открыть главное окно редактора анимаций"
        toolbar.add_item(cmd_show)
        
        cmd_play = UI::Command.new("Play / Pause") {
          toggle_playback
        }
        cmd_play.small_icon = File.join(icon_dir, "play_pause.svg")
        cmd_play.large_icon = File.join(icon_dir, "play_pause.svg")
        cmd_play.tooltip = "Воспроизведение / Пауза"
        cmd_play.status_bar_text = "Запустить или приостановить воспроизведение анимации"
        toolbar.add_item(cmd_play)
        
        cmd_stop = UI::Command.new("Stop") {
          stop_playback
        }
        cmd_stop.small_icon = File.join(icon_dir, "stop.svg")
        cmd_stop.large_icon = File.join(icon_dir, "stop.svg")
        cmd_stop.tooltip = "Остановить"
        cmd_stop.status_bar_text = "Остановить анимацию и вернуться к кадру 0"
        toolbar.add_item(cmd_stop)
        
        cmd_scen = UI::Command.new("Select Scenario") {
          select_scenario
        }
        cmd_scen.small_icon = File.join(icon_dir, "scenario.svg")
        cmd_scen.large_icon = File.join(icon_dir, "scenario.svg")
        cmd_scen.tooltip = "Выбрать сценарий"
        cmd_scen.status_bar_text = "Выбрать активный сценарий анимации"
        toolbar.add_item(cmd_scen)
        
        toolbar.restore
        if toolbar.get_last_state == TB_NEVER_SHOWN
          toolbar.show
        end
        
        file_loaded(__FILE__)
      end
    end
  end
end
