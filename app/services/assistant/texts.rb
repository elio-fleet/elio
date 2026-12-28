# Changes every text of an answer (nested hashes and arrays), and nothing else.
module Assistant::Texts
  def self.map(value, &block)
    case value
    when String then yield value
    when Array then value.map { |item| map(item, &block) }
    when Hash then value.transform_values { |item| map(item, &block) }
    else value
    end
  end
end
