# Optional RGSS2 menu. Appended to the existing preload only when enabled.
module SafariVxCheats
  @wall = false
  @open = false
  @held = 0
  @release_shift = false
  ROOT = ["アイテム", "武器", "防具", "所持金 +10000", "壁抜け"].freeze

  def self.tick
    return if @open
    unless defined?(Scene_Map) && $scene.is_a?(Scene_Map) && $game_party && $game_player
      @held = 0
      return
    end
    unless Input.press?(Input::A)
      @release_shift = false
      @held = 0
      return
    end
    return if @release_shift
    @held += 1
    return if @held < 30
    @held = 0
    @release_shift = true
    menu
  rescue StandardError => error
    SafariTrace.mark("cheat menu error #{error.class}: #{error.message}")
  end

  def self.toggle_wall
    player_class = $game_player.class
    unless @patched_player_class == player_class
      original = player_class.instance_method(:passable?)
      player_class.define_method(:passable?) do |*args, &block|
        previous = @through
        begin
          @through = true if equal?($game_player) && SafariVxCheats.wall?
          original.bind(self).call(*args, &block)
        ensure
          @through = previous
        end
      end
      @patched_player_class = player_class
    end
    @wall = !@wall
  end

  def self.wall?
    @wall
  end

  def self.menu
    @open = true
    SafariTrace.mark("cheat menu opened")
    width = [Graphics.width - 16, 512].min
    height = [Graphics.height - 16, 380].min
    rows = [(height - 90) / 25, 1].max
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    viewport.z = 100_000
    sprite = Sprite.new(viewport)
    bitmap = Bitmap.new(width, height)
    sprite.bitmap = bitmap
    sprite.x = (Graphics.width - width) / 2
    sprite.y = (Graphics.height - height) / 2
    catalog, index, category, quantity = nil, 0, 0, 1
    current_message = ""
    released = false
    redraw = true
    loop do
      Graphics.update
      Input.update
      unless released
        released = !Input.press?(Input::A) && !Input.press?(Input::B) && !Input.press?(Input::C)
      end
      if released
        if Input.trigger?(Input::B)
          break unless catalog
          catalog, index = nil, category
          current_message = ""
          redraw = true
        elsif Input.repeat?(Input::UP) || Input.repeat?(Input::DOWN)
          length = catalog ? catalog.length : ROOT.length
          index = (index + (Input.repeat?(Input::UP) ? -1 : 1)) % length unless length.zero?
          redraw = true
        elsif catalog && (Input.repeat?(Input::LEFT) || Input.repeat?(Input::RIGHT))
          quantity = [[quantity + (Input.repeat?(Input::LEFT) ? -1 : 1), 1].max, 99].min
          redraw = true
        elsif Input.trigger?(Input::C)
          if catalog
            item = catalog[index]
            if item
              before = $game_party.item_number(item)
              $game_party.gain_item(item, quantity)
              added = $game_party.item_number(item) - before
              current_message = "#{item.name} を #{added} 個追加"
            end
          elsif index < 3
            category = index
            catalog = [$data_items, $data_weapons, $data_armors][index].compact
            catalog = catalog.select { |item| !item.name.to_s.strip.empty? }
            index, quantity = 0, 1
            current_message = ""
          elsif index == 3
            before = $game_party.gold
            $game_party.gain_gold(10_000)
            current_message = "所持金 +#{$game_party.gold - before}"
          else
            toggle_wall
            current_message = @wall ? "壁抜け ON" : "壁抜け OFF"
          end
          redraw = true
        end
      end
      if redraw
        labels = catalog || ROOT
        bitmap.clear
        bitmap.fill_rect(0, 0, width, height, Color.new(12, 22, 42, 250))
        bitmap.draw_text(12, 4, width - 24, 28, catalog ? "#{ROOT[category]}  x#{quantity}" : "チートメニュー")
        top = (index / rows) * rows
        (labels[top, rows] || []).each_with_index do |entry, row|
          y = 34 + row * 25
          if top + row == index
            bitmap.fill_rect(8, y, width - 16, 24, Color.new(36, 92, 148))
          end
          label = catalog ? "#{entry.id}  #{entry.name}" : entry
          label += (@wall ? "  ON" : "  OFF") if !catalog && top + row == 4
          bitmap.draw_text(15, y, width - 30, 24, label)
        end
        bitmap.draw_text(12, height - 54, width - 24, 24, current_message)
        bitmap.draw_text(12, height - 30, width - 24, 24, catalog ? "←→ 個数   Z 追加   X 戻る" : "↑↓ 選択   Z 決定   X 閉じる")
        redraw = false
      end
    end
  ensure
    sprite.dispose if sprite
    bitmap.dispose if bitmap
    viewport.dispose if viewport
    @open = false
    SafariTrace.mark("cheat menu closed")
  end
end
