require 'application_system_test_case'

class AccessibilityTest < ApplicationSystemTestCase
  def setup
    Configuration.stubs(:default_to_dark_mode?).returns(false)
  end

  test 'contrast watcher detects violations on page load' do
    with_modified_env(OOD_BRAND_BG_COLOR: 'cadetblue') do 
      error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
        visit('/')
      end
      assert_match(/Contrast check failed/, error.message)
      assert_match(/"fg":"rgb\(255, 255, 255\)"/, error.message)
      assert_match(/"bg":"rgb\(95, 158, 160\)"/, error.message)
      assert_match(/"ratio":3\.05/, error.message)
      assert_match(/"tag":"SPAN"/, error.message)
    end
  end

  test 'contrast watcher detects violations from style changes' do
    visit files_url(Rails.root.to_s)
    text = find('#directory-contents_info')
    text.execute_script('this.style = "color: darkseagreen"')
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      find('#path-breadcrumbs')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"fg":"rgb\(143, 188, 143\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":2\.15/, error.message)
    assert_match(/"tag":"DIV"/, error.message)
  end

  test 'contrast watcher detects violations from class changes' do
    visit files_url(Rails.root.to_s)
    button = find('#path-breadcrumbs')
    button.execute_script('this.classList.add("bg-danger")')
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      find('#path-breadcrumbs')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"fg":"rgb\(31, 110, 178\)"/, error.message)
    assert_match(/"bg":"rgb\(220, 53, 69\)"/, error.message)
    assert_match(/"ratio":1\.18/, error.message)
    assert_match(/"tag":"A"/, error.message)
  end

  test 'element with css transition' do
    visit files_url(Rails.root.to_s)
    button = find('#copy-move-btn')
    button.execute_script('this.classList.add("bg-danger")')
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      find('#copy-move-btn')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"fg":"rgb\(33, 37, 41\)"/, error.message)
    assert_match(/"bg":"rgb\(220, 53, 69\)"/, error.message)
    assert_match(/"ratio":3\.41/, error.message)
    assert_match(/"tag":"BUTTON"/, error.message)
  end

  test 'contrast watcher detects violations from inserted elements' do
    NEW_ELEMENT_SCRIPT = <<~HEREDOC
      span = document.createElement('span');
      span.textContent = 'NEW ELEMENT';
      span.style = 'color: lightgrey';
      document.getElementById('main_container').appendChild(span);
    HEREDOC
    visit('/')
    page.execute_script(NEW_ELEMENT_SCRIPT)
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"fg":"rgb\(211, 211, 211\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":1\.5/, error.message)
    assert_match(/"tag":"SPAN"/, error.message)
  end

  test 'contrast watcher detects icon violations' do
    visit('/')
    page.execute_script(<<~JS)
      const icon = document.createElement('i');
      icon.className = 'fas fa-pen fa-fw';
      icon.style = 'color: lightgrey';
      document.getElementById('main_container').appendChild(icon);
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"tag":"I"/, error.message)
    assert_match(/"text":"icon: fas fa-pen fa-fw"/, error.message)
    assert_match(/"fg":"rgb\(211, 211, 211\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":1\.5/, error.message)
    assert_match(/"required":3/, error.message)
  end

  test 'contrast watcher detects icon violations in striped table rows' do
    visit('/')
    page.execute_script(<<~JS)
      const table = document.createElement('table');
      table.className = 'table table-striped';
      table.innerHTML = '<tbody><tr><td><i class="fas fa-folder fa-fw"></i></td></tr></tbody>';
      table.querySelector('i').style = 'color: gold';
      document.getElementById('main_container').appendChild(table);
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"text":"icon: fas fa-folder fa-fw"/, error.message)
    assert_match(/"fg":"rgb\(255, 215, 0\)"/, error.message)
    assert_match(/"bg":"rgb\(242, 242, 242\)"/, error.message)
    assert_match(/"ratio":1\.25/, error.message)
  end

  test 'contrast watcher uses the non-text ratio for icons' do
    visit('/')
    # grey on white is 3.95:1, would fail as text but is fine for an icon
    page.execute_script(<<~JS)
      const icon = document.createElement('i');
      icon.className = 'fas fa-pen fa-fw';
      icon.style = 'color: grey';
      document.getElementById('main_container').appendChild(icon);
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher accepts outlined icons' do
    visit('/')
    # gold alone is 1.25:1 on a striped row, the dark outline from .color-gold makes it pass
    page.execute_script(<<~JS)
      const table = document.createElement('table');
      table.className = 'table table-striped';
      table.innerHTML = '<tbody><tr><td><span class="fa fa-folder color-gold"></span></td></tr></tbody>';
      document.getElementById('main_container').appendChild(table);
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher detects svg graphic violations' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<svg width="20" height="20"><circle cx="10" cy="10" r="8" fill="lightgrey"/></svg>');
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"tag":"circle"/, error.message)
    assert_match(/"text":"svg graphic: circle"/, error.message)
    assert_match(/"fg":"rgb\(211, 211, 211\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":1\.5/, error.message)
    assert_match(/"required":3/, error.message)
  end

  test 'contrast watcher ignores transparent svg strokes' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<svg width="50" height="20"><path d="M0 10 L50 10" stroke="transparent" stroke-width="20" fill="none"/></svg>');
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher skips exempt elements' do
    visit('/')
    # uppy's remove file button, a white x drawn over a dark circle
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<button class="uppy-Dashboard-Item-action--remove"><svg width="18" height="18" viewBox="0 0 18 18">' +
        '<path d="M9 0C4 0 0 4 0 9s4 9 9 9 9-4 9-9-4-9-9-9z"/><path fill="#FFF" d="M5 5 L13 13 L12 14 L4 6z"/></svg></button>');
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher detects component boundary violations' do
    visit('/')
    page.execute_script(<<~JS)
      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'form-control';
      input.style = 'border-color: rgb(248, 249, 250)';
      document.getElementById('main_container').appendChild(input);
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"tag":"INPUT"/, error.message)
    assert_match(/"text":"component boundary: INPUT text"/, error.message)
    assert_match(/"fg":"rgb\(248, 249, 250\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":1\.05/, error.message)
    assert_match(/"required":3/, error.message)
  end

  test 'contrast watcher ignores disabled component boundaries' do
    visit('/')
    page.execute_script(<<~JS)
      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'form-control';
      input.style = 'border-color: rgb(248, 249, 250)';
      input.disabled = true;
      document.getElementById('main_container').appendChild(input);
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher ignores button boundaries' do
    visit('/')
    # buttons are identified by their text, so a light border is fine
    page.execute_script(<<~JS)
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'btn';
      button.textContent = 'Light';
      button.style = 'background-color: rgb(248, 249, 250); border-color: rgb(248, 249, 250)';
      document.getElementById('main_container').appendChild(button);
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher detects progress bar violations' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<div class="progress"><div class="progress-bar bg-info w-50"></div></div>');
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"text":"component boundary: DIV progress-bar bg-info w-50"/, error.message)
    assert_match(/"fg":"rgb\(13, 202, 240\)"/, error.message)
    assert_match(/"bg":"rgb\(233, 236, 239\)"/, error.message)
    assert_match(/"ratio":1\.65/, error.message)
    assert_match(/"required":3/, error.message)
  end

  test 'contrast watcher fails widgets the browser draws itself' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend', '<input type="checkbox">');
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/The browser draws this widget itself/, error.message)
    assert_match(/"type":"checkbox"/, error.message)
  end

  test 'contrast watcher ignores inactive elements' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<button type="button" disabled><span style="color: lightgrey">Disabled</span></button>' +
        '<a class="btn disabled" style="color: lightgrey">Disabled link</a>');
    JS
    assert_selector('#main_container')
  end

  test 'contrast watcher blends translucent colors' do
    visit('/')
    page.execute_script(<<~JS)
      const span = document.createElement('span');
      span.textContent = 'Faint';
      span.style = 'color: rgba(0, 0, 0, 0.2)';
      document.getElementById('main_container').appendChild(span);
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Contrast check failed/, error.message)
    assert_match(/"fg":"rgb\(204, 204, 204\)"/, error.message)
    assert_match(/"bg":"rgb\(255, 255, 255\)"/, error.message)
    assert_match(/"ratio":1\.61/, error.message)
  end

  test 'contrast watcher fails colors it cannot read' do
    visit('/')
    page.execute_script(<<~JS)
      document.getElementById('main_container').insertAdjacentHTML('beforeend',
        '<svg width="20" height="20"><defs><linearGradient id="fade"><stop offset="0" stop-color="grey"/></linearGradient></defs>' +
        '<rect width="20" height="20" fill="url(#fade)"/></svg>');
    JS
    error = assert_raises(Selenium::WebDriver::Error::JavascriptError) do
      assert_selector('#main_container')
    end
    assert_match(/Could not read the color/, error.message)
  end
end
