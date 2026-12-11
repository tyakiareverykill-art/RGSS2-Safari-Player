# Diagnostics for the mkxp-z CRuby core. Installed before game scripts.
# mkxp-z defines RGSS_VERSION only for RGSS3. RGSS1/2 scripts can
# rely on Ruby 1.8 String inheriting Enumerable#to_a through each_line.
unless defined?(RGSS_VERSION) || String.method_defined?(:to_a)
  class String
    def to_a
      each_line.to_a
    end
  end
  puts "[RGSS COMPAT] Ruby 1.8 String#to_a enabled"
end

module SafariTrace
  @last_sample = {}
  @recent = {}
  @last_frame_sample = nil
  @frames = 0

  def self.now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def self.mark(message)
    puts "[RGSS TRACE] #{message}"
    STDOUT.flush
  rescue StandardError
    # Game calls must still run if the logging stream is unavailable.
  end

  def self.argument(value)
    value.is_a?(String) ? value[0, 140].inspect : value.class.to_s
  end

  def self.begin_asset(label, value)
    started = now
    @recent[label] = argument(value)
    return if started - @last_sample.fetch(label, -10) < 1.0

    @last_sample[label] = started
    mark("#{label} begin #{argument(value)}")
    started
  end

  def self.end_asset(label, started)
    mark("#{label} end #{((now - started) * 1000).round}ms") if started
  end

  def self.after_frame
    @frames += 1
    current = now
    if !defined?(RGSS_VERSION) && (!defined?(SAFARI_BATTLE_HUD) || SAFARI_BATTLE_HUD)
      sample_battle_hud(current)
    end
    return if @last_frame_sample && current - @last_frame_sample < 2.0

    map = defined?($game_map) && $game_map
    map_id = map ? map.instance_variable_get(:@map_id) : nil
    scene = defined?($scene) && $scene
    assets = @recent.map { |kind, value| "#{kind}=#{value}" }.join(" ")
    rate = @last_frame_sample ? (@frames / (current - @last_frame_sample)).round(1) : "-"
    mark("Graphics.update count=#{@frames} fps=#{rate} map=#{map_id || '-'} scene=#{scene ? scene.class : '-'} #{assets}")
    @frames = 0
    @last_frame_sample = current
  end

  def self.sample_battle_hud(current)
    return if @next_battle_sample && current < @next_battle_sample

    @next_battle_sample = current + 0.3
    rows = []
    if defined?(Scene_Battle) && $scene.is_a?(Scene_Battle) && $game_party
      rows = $game_party.members.first(12).filter_map do |actor|
        next unless actor && [:hp, :maxhp, :mp, :maxmp].all? { |stat| actor.respond_to?(stat) }

        name = actor.name.to_s.encode("UTF-8", invalid: :replace, undef: :replace)[0, 40].unpack1("H*")
        [name, actor.hp.to_i, actor.maxhp.to_i, actor.mp.to_i, actor.maxmp.to_i].join(",")
      end
    end
    payload = rows.empty? ? "-" : rows.join(";")
    return if payload == (@battle_hud || "-")

    puts "[RGSS BATTLE HUD] #{payload}"
    STDOUT.flush
    @battle_hud = payload
  rescue StandardError => error
    mark("battle HUD unavailable (#{error.class})") unless @battle_hud_error
    @battle_hud_error = true
    @next_battle_sample = current + 2.0
  end

  def self.wrap_asset(owner, method, label)
    return unless owner.method_defined?(method) || owner.private_method_defined?(method)

    original = owner.instance_method(method)
    visibility = owner.private_method_defined?(method) ? :private : :public
    owner.class_eval do
      define_method(method) do |*args, &block|
        token = SafariTrace.begin_asset(label, args.first)
        result = original.bind(self).call(*args, &block)
        SafariTrace.end_asset(label, token)
        result
      rescue StandardError => error
        SafariTrace.mark("#{label} exception #{error.class} asset=#{SafariTrace.argument(args.first)}")
        raise
      end
      send(visibility, method)
    end
  end
end

SafariTrace.mark("preload active")
if !defined?(SAFARI_ASSET_TRACE) || SAFARI_ASSET_TRACE
  SafariTrace.wrap_asset(Bitmap, :initialize, "Bitmap") if defined?(Bitmap)
  if defined?(Audio)
    [:bgm_play, :bgs_play, :me_play, :se_play].each do |method|
      SafariTrace.wrap_asset(Audio.singleton_class, method, "Audio.#{method}")
    end
  end
elsif defined?(Warning) && Warning.respond_to?(:warn)
  warn_original = Warning.method(:warn)
  Warning.define_singleton_method(:warn) do |message, **options|
    next if message.include?("warning: Object#id will be deprecated; use Object#object_id")

    warn_original.call(message, **options)
  end
end
if defined?(Graphics) && Graphics.respond_to?(:update)
  owner = Graphics.singleton_class
  original = owner.instance_method(:update)
  owner.define_method(:update) do |*args, &block|
    result = original.bind(self).call(*args, &block)
    SafariTrace.after_frame
    SafariVxCheats.tick if defined?(SafariVxCheats) && !defined?(RGSS_VERSION)
    result
  end
end
