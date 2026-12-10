# Optional RGSS2 menu. Appended to the existing preload only when enabled.
module SafariVxCheats
  @wall = false
  @no_encounters = false
  @encounter_player_classes = {}
  @open = false
  ROOT = ["アイテム", "武器", "防具", "所持金 +10000", "壁抜け", "パーティのレベルアップ",
          "ランダムエンカウントなし", "パーティメンバーのHPを1にする",
          "全パッシブスキルを取得・マスター"].freeze
  LEVELS = 5
  ENCOUNTERS = 6
  HP_TO_ONE = 7
  MASTER_PASSIVES = 8

  def self.tick
    return if @open
    return unless defined?(Scene_Map) && $scene.is_a?(Scene_Map) && $game_party && $game_player
    menu if Input.trigger?(Input::SHIFT)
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

  def self.toggle_encounters
    player_class = $game_player.class
    unless @encounter_player_classes[player_class]
      method = :make_encounter_troop_id
      return "このゲームのランダムエンカウントには未対応です" unless player_class.method_defined?(method)

      original = player_class.instance_method(method)
      player_class.define_method(method) do |*args, &block|
        next 0 if equal?($game_player) && SafariVxCheats.no_encounters?

        original.bind(self).call(*args, &block)
      end
      @encounter_player_classes[player_class] = true
    end
    @no_encounters = !@no_encounters
    "ランダムエンカウントなし #{@no_encounters ? 'ON' : 'OFF'}"
  end

  def self.no_encounters?
    @no_encounters
  end

  def self.master_passives
    actors = $game_party.members.compact
    return "対象のメンバーがいません" if actors.empty?

    skills = ($data_skills || []).compact.select { |skill| skill.respond_to?(:passive?) && skill.passive? && !skill.name.to_s.strip.empty? }
    return "対応するパッシブスキルが見つかりません" if skills.empty?
    unless skills.all? { |skill| skill.respond_to?(:need_ap) } &&
           actors.all? { |actor| [:skills, :learn_skill, :skill_ap, :change_ap, :restore_passive_rev].all? { |method| actor.respond_to?(method) } }
      return "このゲームのマスター方式には未対応です"
    end

    mastered = 0
    actors.each do |actor|
      skills.each do |skill|
        required = skill.need_ap
        actor.change_ap(skill, required) if required > 0 && actor.skill_ap(skill.id) < required
      end
      available = actor.skills.map(&:id)
      skills.each { |skill| actor.learn_skill(skill.id) unless available.include?(skill.id) }
      actor.restore_passive_rev
      available = actor.skills.map(&:id)
      mastered += skills.count { |skill| available.include?(skill.id) && actor.skill_ap(skill.id) >= skill.need_ap }
    end
    total = actors.length * skills.length
    return "全員がマスター（#{actors.length}人 × #{skills.length}種）" if mastered == total

    "マスター確認 #{mastered} / #{total} 件"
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
    confirm_master = false
    loop do
      Graphics.update
      Input.update
      unless released
        released = !Input.press?(Input::A) && !Input.press?(Input::B) && !Input.press?(Input::C)
      end
      if released
        if Input.trigger?(Input::B)
          if confirm_master
            confirm_master = false
          elsif catalog
            catalog, index = nil, category
          else
            break
          end
          current_message = ""
          redraw = true
        elsif Input.repeat?(Input::UP) || Input.repeat?(Input::DOWN)
          current_message = "" if confirm_master
          confirm_master = false
          length = catalog ? catalog.length : ROOT.length
          index = (index + (Input.repeat?(Input::UP) ? -1 : 1)) % length unless length.zero?
          redraw = true
        elsif catalog && category != HP_TO_ONE && (Input.repeat?(Input::LEFT) || Input.repeat?(Input::RIGHT))
          quantity = [[quantity + (Input.repeat?(Input::LEFT) ? -1 : 1), 1].max, 99].min
          redraw = true
        elsif Input.trigger?(Input::C)
          if catalog
            item = catalog[index]
            if item && category == LEVELS
              before = item.level
              item.change_level(before + quantity, false)
              current_message = "#{item.name} Lv.#{before} → Lv.#{item.level}"
            elsif item && category == HP_TO_ONE
              before = item.hp
              if before.zero?
                current_message = "#{item.name} のHPは0です。変更しません"
              elsif before == 1
                current_message = "#{item.name} のHPはすでに1です"
              else
                item.hp = 1
                current_message = "#{item.name} HP #{before} → #{item.hp}"
              end
            elsif item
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
          elsif index == LEVELS || index == HP_TO_ONE
            category = index
            catalog = $game_party.members.compact
            index, quantity = 0, 1
            current_message = catalog.empty? ? "対象のメンバーがいません" : ""
          elsif index == ENCOUNTERS
            current_message = toggle_encounters
          elsif index == MASTER_PASSIVES
            if confirm_master
              confirm_master = false
              current_message = master_passives
            else
              confirm_master = true
              current_message = "全員に適用します。Zで実行、Xで取消"
            end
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
        levels = catalog && category == LEVELS
        hp_to_one = catalog && category == HP_TO_ONE
        title = catalog ? ROOT[category] : "チートメニュー"
        title += levels ? "  +#{quantity} Lv" : "  x#{quantity}" if catalog && !hp_to_one
        bitmap.draw_text(12, 4, width - 24, 28, title)
        top = (index / rows) * rows
        (labels[top, rows] || []).each_with_index do |entry, row|
          y = 34 + row * 25
          if top + row == index
            bitmap.fill_rect(8, y, width - 16, 24, Color.new(36, 92, 148))
          end
          label = if levels
                    "#{entry.name}  Lv.#{entry.level}"
                  elsif hp_to_one
                    "#{entry.name}  HP #{entry.hp}"
                  elsif catalog
                    "#{entry.id}  #{entry.name}"
                  else
                    entry
                  end
          label += (@wall ? "  ON" : "  OFF") if !catalog && top + row == 4
          label += (@no_encounters ? "  ON" : "  OFF") if !catalog && top + row == ENCOUNTERS
          bitmap.draw_text(15, y, width - 30, 24, label)
        end
        bitmap.draw_text(12, height - 54, width - 24, 24, current_message)
        help = if hp_to_one
                 "↑↓ 対象を選択   Z HPを1にする   X 戻る"
               elsif levels
                 "←→ 上げるレベル数   Z 決定   X 戻る"
               elsif catalog
                 "←→ 個数   Z 追加   X 戻る"
               else
                 "↑↓ 選択   Z 決定   X 閉じる"
               end
        bitmap.draw_text(12, height - 30, width - 24, 24, help)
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
