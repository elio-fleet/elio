require "test_helper"

class MarkdownTest < ActiveSupport::TestCase
  test "tables, strikethrough, line breaks, autolinks and emoji shortcodes" do
    html = Markdown.html("**b** ~~old~~\nnext :tada: https://example.com\n\n| a |\n|---|\n| 1 |")

    assert_includes html, "<strong>b</strong> <del>old</del><br>\nnext 🎉"
    assert_includes html, %(<a href="https://example.com" rel="noopener noreferrer nofollow" target="_blank">)
    assert_includes html, "<td>1</td>"
  end

  test "no raw HTML, image, script link nor attribute" do
    html = Markdown.html(%(<script>alert(1)</script><b onclick="x">t</b> ![i](https://example.com/i.png) [x](javascript:alert(1))\n\n# Title\n\n```ruby\nputs 1\n```))

    assert_no_match(/<script|<b|<img|javascript|onclick|class=|id=/, html)
    assert_includes html, "<h1>Title</h1>"
  end
end
