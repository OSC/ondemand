# frozen_string_literal: true

require 'application_system_test_case'

class FilesTest < ApplicationSystemTestCase
  MAX_WAIT = 120

  def setup
    FileUtils.rm_rf(DOWNLOAD_DIRECTORY.to_s)
    FileUtils.mkdir_p(DOWNLOAD_DIRECTORY.to_s)
  end

  # Leave fixtures available if the browser reset fails before requests drain.
  def after_teardown
    super
    FileUtils.remove_entry(@upload_fixture_directory) if @upload_fixture_directory
  end

  # Retain upload fixtures for pending table reloads until Rails resets the browser.
  def with_upload_fixture_directory
    @upload_fixture_directory = Dir.mktmpdir
    yield @upload_fixture_directory
  end

  test "visiting files app doesn't raise js errors" do
    # Start with a fresh browser so this test only sees its own console messages.
    Capybara.current_session.quit
    visit files_url(Rails.root.to_s)

    assert_selector '#directory-contents tbody a', exact_text: 'app'
    messages = page.driver.browser.logs.get(:browser)
    content = messages.join("\n")
    assert_equal 0, messages.length, "console error messages include:\n\n#{content}\n\n"
  end

  test 'visiting files app directory' do
    visit files_url(Rails.root.to_s)
    find('tbody a', exact_text: 'app').ancestor('tr').find('input[type="checkbox"]').click
    assert_selector '.selected', count: 1
    find('tbody a', exact_text: 'config').ancestor('tr').find('input[type="checkbox"]').click
    assert_selector '.selected', count: 2
  end

  test 'select all checkbox responds to enter key' do
    Dir.mktmpdir do |dir|
      %w[a.txt b.txt c.txt].each { |f| FileUtils.touch(File.join(dir, f)) }

      visit files_url(dir)
      assert_selector '#directory-contents tbody tr', count: 3

      find('#select_all').send_keys(:return)
      assert_selector '#select_all:checked'
      assert_selector '.selected', count: 3

      find('#select_all').send_keys(:return)
      assert_selector '#select_all:not(:checked)'
      assert_selector '.selected', count: 0
    end
  end

  test 'type header hides at narrow widths based on owner and mode visibility' do
    original_size = page.current_window.size

    Dir.mktmpdir do |dir|
      FileUtils.touch(File.join(dir, 'foo.txt'))
      visit files_url(dir)
      assert_selector '#directory-contents tbody .fa-file', count: 1
      assert_type_header_visibility({ 500 => false, 700 => true, 800 => false, 1100 => true })

      find('#show-owner-mode').click
      assert_selector '#directory-contents th', text: 'Owner'
      assert_type_header_visibility({ 500 => false, 800 => false, 1100 => true, 700 => false })

      # the saved owner/mode choice is applied on page load
      visit files_url(dir)
      assert_selector '#directory-contents tbody .fa-file', count: 1
      assert_type_header_visibility({ 700 => false })
    end
  ensure
    page.current_window.resize_to(*original_size)
  end

  def assert_type_header_visibility(visibility_by_width)
    visibility_by_width.each do |width, visible|
      page.current_window.resize_to(width, 1400)
      assert_selector '#directory-contents .type-header', visible: visible ? :visible : :hidden
    end
  end
  
  test 'visiting files app with bad directory does not duplicate errors' do
    bad_path = Rails.root / "nonexistent"
    visit files_url(bad_path.to_s)
    find('table')
    assert_selector '.alert-danger', count: 1
  end

  test 'adding new file' do
    Dir.mktmpdir do |dir|
      visit files_url(dir)
      find('#new-file-btn').click
      assert page.evaluate_script('document.activeElement === document.getElementById("files_input_modal_input")')
      find('#files_input_modal_input').set('bar.txt')
      find('#files_input_modal_ok_button').click
      assert_selector('tbody a', exact_text: 'bar.txt')
      assert File.file? File.join(dir, 'bar.txt')
    end
  end

  test 'adding a new directory' do
    Dir.mktmpdir do |dir|
      visit files_url(dir)
      find('#new-dir-btn').click
      assert page.evaluate_script('document.activeElement === document.getElementById("files_input_modal_input")')
      find('#files_input_modal_input').set('bar')
      find('#files_input_modal_ok_button').click
      assert_selector('tbody a[data-type="d"]', exact_text: 'bar')
      assert File.directory? File.join(dir, 'bar')
    end
  end

  test 'reports errors when creating new directories and files' do
    Dir.mktmpdir do |dir|
      dir = Pathname.new(dir)
      unwritable_dir = dir.join('unwritable')
      unwritable_dir.mkdir
      `chmod -w #{unwritable_dir}`
      
      visit files_url(unwritable_dir)
      find('#new-file-btn').click
      find('#files_input_modal_input').set('bar.txt')
      find('#files_input_modal_ok_button').click
      msg = "Error occurred when attempting to create new file: Permission denied @ rb_sysopen - #{unwritable_dir.join('bar.txt')}"
      assert_selector('.alert-danger', text: msg)

      find('.alert-danger .btn-close').click
      refute_selector('.alert-danger')
      find('#new-dir-btn').click
      find('#files_input_modal_input').set('bar')
      find('#files_input_modal_ok_button').click
      msg = "Error occurred when attempting to create new directory: Permission denied @ dir_s_mkdir - #{unwritable_dir.join('bar')}"
      assert_selector('.alert-danger', text: msg)
    end
  end

  test 'navigation stays on the same page' do 
    Dir.mktmpdir do |dir|
      `mkdir -p #{dir}/subdir #{dir}/fav_dir`
      `touch #{dir}/subdir/foo.txt`
      `touch #{dir}/fav_dir/bar.txt`
      favorites = [FavoritePath.new("#{dir}/fav_dir")]
      OodFilesApp.stubs(:candidate_favorite_paths).returns(favorites)

      visit files_url(dir)

      assert_selector '#directory-contents tbody tr', count: 2

      # standard navigation (link in table)
      expect_no_page_reload do
        find('#directory-contents a', exact_text: 'subdir').click
        assert_selector('tbody a', exact_text: 'foo.txt')
      end

      # breadcrumb navigation
      expect_no_page_reload do
        dirname = dir.split('/')[2]
        find('li.breadcrumb-item a', exact_text: "#{dirname} /").click
        assert_selector('tbody a', exact_text: 'subdir')
      end

      # favorites navigation
      expect_no_page_reload do
        find('#favorites a', exact_text: "#{dir}/fav_dir").click
        assert_selector('tbody a', exact_text: 'bar.txt')
      end
    end
  end

  # Regression test for #5628: long favorite paths used to overflow the
  # sidebar container because the anchor elements had no width constraint.
  test 'long favorite path stays within the sidebar container (regression #5628)' do
    Dir.mktmpdir do |dir|
      long_subdir = 'a' * 100
      long_path = "#{dir}/#{long_subdir}"
      `mkdir -p #{long_path}`
      OodFilesApp.stubs(:candidate_favorite_paths).returns([FavoritePath.new(long_path)])

      visit files_url(dir)

      container_width = find('#favorites').rect.width
      anchor_width = find('#favorites a', text: long_subdir).rect.width
      assert anchor_width <= container_width,
             "favorite anchor (#{anchor_width}px) exceeds sidebar container (#{container_width}px)"
    end
  end
  
  # Regression test for #6228: a single long directory name used to overflow
  # the files breadcrumbs even though path segments wrap between directories.
  test 'long directory name in breadcrumbs stays within the container (regression #6228)' do
    Dir.mktmpdir do |dir|
      long_subdir = 'a' * 150
      long_path = "#{dir}/#{long_subdir}"
      `mkdir -p #{long_path}`

      visit files_url(long_path)

      container_width = find('#path-breadcrumbs').rect.width
      segment_width = find('#path-breadcrumbs .breadcrumb-item', text: long_subdir).rect.width
      assert segment_width <= container_width,
             "breadcrumb segment (#{segment_width}px) exceeds breadcrumbs container (#{container_width}px)"
    end
  end

  test 'long error path in delete-failure collapsible detail stays within its container (regression #6097)' do
    Dir.mktmpdir do |dir|
      dir = Pathname.new(dir)
      unwritable_dir = dir.join('a' * 150, 'unwritable')
      unwritable_dir.mkpath
      FileUtils.touch(unwritable_dir.join('victim.txt'))
      `chmod -w #{unwritable_dir}`

      visit files_url(unwritable_dir)
      find('tbody a', exact_text: 'victim.txt').ancestor('tr').check
      accept_alert do
        find('#delete-btn').click
      end

      alert = find('.transfers-status .alert-danger', wait: MAX_WAIT)
      alert.find('button', text: 'See details').click
      find('.transfers-status .alert-danger .collapse.show pre.card-body', wait: MAX_WAIT)

      pre_width = page.evaluate_script(<<~JS)
        document.querySelector('.transfers-status .alert-danger .collapse.show pre.card-body')
          .getBoundingClientRect().width
      JS
      assert pre_width <= page.evaluate_script('window.innerWidth'),
             "error detail pre (#{pre_width}px) is wider than viewport (#{page.evaluate_script('window.innerWidth')}px); long path did not wrap"
    ensure
      `chmod +w #{unwritable_dir}` if unwritable_dir&.exist?
    end
  end

  test 'copying files' do
    visit files_url(Rails.root.to_s)
    ['app', 'config', 'manifest.yml'].each do |f|
      find('a', exact_text: f).ancestor('tr').find('input[type="checkbox"]').click
    end
    assert_selector '.selected', count: 3

    find('#copy-move-btn').click

    assert_selector '#clipboard li', count: 3

    Dir.mktmpdir do |dir|
      visit files_url(dir)

      # one row: No data available in table
      assert_selector '#directory-contents tbody tr', count: 1
      find('#clipboard-copy-to-dir').click

      # files are copying but it takes a little while
      find('tbody a', exact_text: 'app', wait: MAX_WAIT)
      find('tbody a', exact_text: 'config', wait: MAX_WAIT)
      find('tbody a', exact_text: 'manifest.yml', wait: MAX_WAIT)

      # with copying done, let's assert on the UI and the file system
      assert_selector 'span', text: '100% copy files', count: 1
      assert_equal '', `diff -rq #{File.join(dir, 'app')} #{Rails.root.join('app')}`.strip,
                   'failed to recursively copy app dir'
      assert_equal '', `diff -rq #{File.join(dir, 'config')} #{Rails.root.join('config')}`.strip,
                   'failed to recursively copy config dir'
      assert_equal '', `diff -q #{File.join(dir, 'manifest.yml')} #{Rails.root.join('manifest.yml')}`.strip,
                   'failed to copy manifest.yml'

      sleep 6 # need to guarantee that this disappears after 5 seconds.
      assert_selector 'span', text: '100% copy files', count: 0
    end
  end

  test 'clipboard stays on screen above the favorites when copying many files' do
    Dir.mktmpdir do |dir|
      100.times { |i| FileUtils.touch("#{dir}/file_#{i}.txt") }

      visit files_url(dir)
      find('#select_all').click
      find('#copy-move-btn').click
      assert_selector '#clipboard li', count: 100

      # only one clipboard, spanning the page above the favorites and table
      assert_selector '#clipboard', count: 1
      assert find('#clipboard').rect.y < find('#favorites').rect.y

      # the file list scrolls so the copy and move buttons stay on screen
      buttons_bottom = evaluate_script("document.getElementById('clipboard-move-to-dir').getBoundingClientRect().bottom")
      window_height = evaluate_script('window.innerHeight')
      assert buttons_bottom < window_height, "clipboard buttons (#{buttons_bottom}px) are below the window"
    end
  end

  test 'copying files with ctrl-c and ctrl-v keyboard shortcuts' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      FileUtils.touch("#{dir}/src/foo.txt")
      FileUtils.touch("#{dir}/src/bar.txt")

      visit files_url("#{dir}/src")
      find('tbody a', exact_text: 'foo.txt').ancestor('tr').find('input[type="checkbox"]').click
      find('tbody a', exact_text: 'bar.txt').ancestor('tr').find('input[type="checkbox"]').click
      assert_selector '.selected', count: 2

      # Focus remains on the checkbox after selection; shortcuts should still work.
      page.send_keys([:control, 'c'])

      assert_selector '#clipboard li', count: 2
      assert_selector '#clipboard li', text: 'foo.txt'
      assert_selector '#clipboard li', text: 'bar.txt'

      visit files_url("#{dir}/dest")
      assert_selector '#clipboard li', count: 2

      find('#directory-contents').click
      page.send_keys([:control, 'v'])

      find('tbody a', exact_text: 'foo.txt', wait: MAX_WAIT)
      find('tbody a', exact_text: 'bar.txt', wait: MAX_WAIT)

      assert File.file?(File.join(dir, 'dest', 'foo.txt'))
      assert File.file?(File.join(dir, 'dest', 'bar.txt'))
      assert File.file?(File.join(dir, 'src', 'foo.txt'))
      assert File.file?(File.join(dir, 'src', 'bar.txt'))
    end
  end

  test 'moving files with ctrl-x and ctrl-v keyboard shortcuts' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      FileUtils.touch("#{dir}/src/foo.txt")
      FileUtils.touch("#{dir}/src/bar.txt")

      visit files_url("#{dir}/src")
      find('tbody a', exact_text: 'foo.txt').ancestor('tr').find('input[type="checkbox"]').click
      find('tbody a', exact_text: 'bar.txt').ancestor('tr').find('input[type="checkbox"]').click
      assert_selector '.selected', count: 2

      page.send_keys([:control, 'x'])

      assert_selector '#clipboard li', count: 2
      assert_selector '#clipboard li', text: 'foo.txt'
      assert_selector '#clipboard li', text: 'bar.txt'

      visit files_url("#{dir}/dest")
      assert_selector '#clipboard li', count: 2

      find('#directory-contents').click
      page.send_keys([:control, 'v'])

      find('tbody a', exact_text: 'foo.txt', wait: MAX_WAIT)
      find('tbody a', exact_text: 'bar.txt', wait: MAX_WAIT)

      assert File.file?(File.join(dir, 'dest', 'foo.txt'))
      assert File.file?(File.join(dir, 'dest', 'bar.txt'))
      refute File.exist?(File.join(dir, 'src', 'foo.txt'))
      refute File.exist?(File.join(dir, 'src', 'bar.txt'))
    end
  end

  test 'ctrl-v defaults to copy after opening clipboard with copy-move button' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      FileUtils.touch("#{dir}/src/foo.txt")

      visit files_url("#{dir}/src")
      find('tbody a', exact_text: 'foo.txt').ancestor('tr').find('input[type="checkbox"]').click
      assert_selector '.selected', count: 1

      # Opening via the button (not Ctrl+X) should default Ctrl+V to copy.
      find('#copy-move-btn').click
      assert_selector '#clipboard li', count: 1

      visit files_url("#{dir}/dest")
      find('#directory-contents').click
      page.send_keys([:control, 'v'])

      find('tbody a', exact_text: 'foo.txt', wait: MAX_WAIT)

      assert File.file?(File.join(dir, 'dest', 'foo.txt'))
      assert File.file?(File.join(dir, 'src', 'foo.txt'))
    end
  end

  test 'cancel a queued copy from Files' do
    adapter = TransferLocalJob.queue_adapter
    TransferLocalJob.queue_adapter = :test

    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      root.join('source.txt').write('data')
      destination = root.join('destination').tap(&:mkpath)

      visit files_url(dir)
      find('tbody a', exact_text: 'source.txt').ancestor('tr').check
      find('#copy-move-btn').click
      visit files_url(destination.to_s)
      find('#clipboard-copy-to-dir').click
      find('.transfers-status .cancel-transfer').click

      assert_selector '.transfers-status [role="alert"]', text: 'Transfer canceled'
      refute_predicate destination.join('source.txt'), :exist?
    end
  ensure
    TransferLocalJob.queue_adapter = adapter
    Transfer.transfers.clear
  end

  test 'a completed asynchronous move refreshes its source directory' do
    adapter = TransferLocalJob.queue_adapter
    TransferLocalJob.queue_adapter = :test
    PosixTransfer.any_instance.stubs(:synchronous?).returns(false)

    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap(&:mkdir)
      destination = root.join('dest').tap(&:mkdir)
      report = source.join('report.txt').tap { |path| path.write('data') }
      files = { report.to_s => destination.join('report.txt').to_s }

      visit files_url(source.to_s)
      assert_selector 'tbody a.name', exact_text: 'report.txt'
      page.execute_script(<<~JS, files)
        $('#directory-contents').trigger('moveFile', { files: arguments[0], from_fs: 'fs', to_fs: 'fs' });
      JS
      assert_selector '.transfers-status .cancel-transfer'
      TransferLocalJob.perform_now(Transfer.transfers.last)

      assert_selector '.transfers-status', text: '100% move files'
      assert_no_selector 'tbody a.name', exact_text: 'report.txt'
      assert_equal 'data', destination.join('report.txt').read
    end
  ensure
    TransferLocalJob.queue_adapter = adapter
    Transfer.transfers.clear
  end

  test 'a synchronous partial move shows its error and refreshes the destination' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      source = root.join('source').tap(&:mkdir)
      destination = root.join('dest').tap(&:mkdir)
      blocked = destination.join('blocked').tap(&:mkdir)
      blocked.chmod(0o555)
      first = source.join('first').tap { |path| path.write('moved') }
      second = source.join('second').tap { |path| path.write('stays') }
      files = {
        first.to_s => destination.join('first').to_s,
        second.to_s => blocked.join('second').to_s
      }

      visit files_url(destination.to_s)
      assert_no_selector 'tbody a.name', exact_text: 'first'
      page.execute_script(<<~JS, files)
        $('#directory-contents').trigger('moveFile', { files: arguments[0], from_fs: 'fs', to_fs: 'fs' });
      JS

      assert_selector '[role="alert"]', text: 'Permission denied'
      assert_selector 'tbody a.name', exact_text: 'first'
      assert_equal 'moved', destination.join('first').read
      assert_equal 'stays', second.read
    ensure
      blocked&.chmod(0o755)
    end
  end

  %i[test inline].each do |adapter|
    test "a mixed copy shows both the error and the copied sibling with the #{adapter} adapter" do
      original = TransferLocalJob.queue_adapter
      TransferLocalJob.queue_adapter = adapter

      Dir.mktmpdir do |dir|
        root = Pathname.new(dir)
        destination = root.join('folder').tap(&:mkpath)
        root.join('sibling.txt').write('data')

        visit files_url(dir)
        assert_selector 'tbody a.name', exact_text: 'sibling.txt'
        find('#select_all').click
        assert_selector 'tbody .selected', count: 2
        find('#copy-move-btn').click
        visit files_url(destination.to_s)
        find('#clipboard-copy-to-dir').click

        if adapter == :test
          assert_selector '.transfers-status .cancel-transfer'
          assert_no_selector '#tloading_spinner', visible: true
          assert_no_selector 'tbody a.name', exact_text: 'sibling.txt'
          TransferLocalJob.perform_now(Transfer.transfers.last)
        end

        assert_selector '.transfers-status [role="alert"]', text: 'An error occurred'
        assert_selector 'tbody a.name', exact_text: 'sibling.txt'
        assert_equal 'data', destination.join('sibling.txt').read
        refute_predicate destination.join('folder'), :exist?
      end
    ensure
      TransferLocalJob.queue_adapter = original
      Transfer.transfers.clear
    end
  end

  test 'copying directory contents with select all' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src/app", "#{dir}/dest"])
      FileUtils.touch("#{dir}/src/app/contents.txt")
      FileUtils.touch("#{dir}/src/foo.txt")
      FileUtils.touch("#{dir}/src/bar.txt")

      visit files_url("#{dir}/src")
      find('#select_all').click

      assert_selector '.selected', count: 3

      find('#copy-move-btn').click

      assert_selector '#clipboard li', count: 3
      assert_selector '#clipboard li', text: 'app'
      assert_selector '#clipboard li', text: 'foo.txt'
      assert_selector '#clipboard li', text: 'bar.txt'

      find('li.breadcrumb-item', text: File.basename(dir)).click
      find('a.name', text: 'dest').click
      assert_current_path(files_path("#{dir}/dest"))

      assert_selector '#clipboard li', count: 3

      find('#clipboard-copy-to-dir').click

      # A directory can appear in the listing before all its files are copied.
      expected_files = ['app/contents.txt', 'foo.txt', 'bar.txt']
      Selenium::WebDriver::Wait.new(timeout: MAX_WAIT, message: 'Copied files never appeared in dest').until do
        expected_files.all? { |file| File.file?(File.join(dir, 'dest', file)) }
      end

      assert_selector('tbody a', exact_text: 'app', wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'foo.txt', wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'bar.txt', wait: MAX_WAIT)
    end
  end

  test 'a refresh during navigation uses the destination without waiting for the older listing' do
    Dir.mktmpdir do |dir|
      destination = File.join(dir, 'dest')
      FileUtils.mkdir_p(destination)
      FileUtils.touch(File.join(destination, 'copied.txt'))

      visit files_url(dir)
      find('tbody a', exact_text: 'dest')
      destination_path = files_path(destination)
      install_listing_request_gate
      page.execute_script(<<~JS, destination_path)
        const listing = $('#directory-contents');
        listing.trigger('goto', { path: arguments[0] });
        listing.trigger('reloadTable');
      JS

      assert_listing_requests([destination_path, destination_path], [true, false])
      assert_listing_loading
      settle_listing_request(1, 'forward')
      assert_current_path(destination_path, wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'copied.txt', wait: MAX_WAIT)
      assert_listing_idle

      settle_listing_request(0, 'resolveEmpty')
      assert_current_path(destination_path)
      assert_selector('tbody a', exact_text: 'copied.txt')
      assert_listing_idle
      assert_no_selector '.alert-danger'
    end
  end

  test 'a successful transfer poll resets the consecutive failure limit' do
    original_adapter = TransferLocalJob.queue_adapter
    TransferLocalJob.queue_adapter = :test
    transfer = nil
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'original.txt')
      File.write(source, 'data')
      files = { source => File.join(dir, 'copied.txt') }
      visit files_url(dir)
      find('tbody a', exact_text: 'original.txt')
      page.execute_script(<<~JS, files)
        const getJSON = $.getJSON;
        window.transferPolls = 0;
        $.getJSON = function(url, success) {
          if (!url.includes('/transfers/')) return getJSON(url, success);
          // Two bursts of errors separated by a successful queued response.
          if ([1, 2, 4, 5].includes(++window.transferPolls)) {
            return $.Deferred().reject().promise();
          }
          return getJSON(url, success);
        };
        $('#directory-contents').trigger('copyFile', { files: arguments[0], from_fs: 'fs', to_fs: 'fs' });
      JS
      Selenium::WebDriver::Wait.new(timeout: MAX_WAIT).until do
        page.evaluate_script('window.transferPolls') >= 4
      end
      transfer = Transfer.transfers.find { |item| item.files == files }
      TransferLocalJob.perform_now(transfer)
      assert_selector 'tbody a', exact_text: 'copied.txt', wait: MAX_WAIT
      assert_no_selector '.alert-danger'
    end
  ensure
    TransferLocalJob.queue_adapter = original_adapter
    Transfer.transfers.delete(transfer) if transfer
  end

  test 'a queued copy finishing during navigation refreshes the pending destination' do
    transfer = nil
    original_adapter = TransferLocalJob.queue_adapter
    TransferLocalJob.queue_adapter = :test
    Dir.mktmpdir do |dir|
      source = File.join(dir, 'report.txt')
      destination = File.join(dir, 'dest')
      FileUtils.mkdir_p(destination)
      File.write(source, 'copied')
      files = { source => File.join(destination, 'report.txt') }
      visit files_url(dir)
      find('tbody a', exact_text: 'dest')
      page.execute_script(<<~JS, files)
        $('#directory-contents').trigger('copyFile', { files: arguments[0], from_fs: 'fs', to_fs: 'fs' });
      JS
      assert_selector '.transfers-status', text: 'waiting to copy files'
      assert_listing_idle
      transfer = Transfer.transfers.find { |item| item.files == files }
      assert transfer&.status&.queued?

      destination_path = files_path(destination)
      install_listing_request_gate(hold_first_body: true)
      page.execute_script("$('#directory-contents').trigger('goto', { path: arguments[0] });", destination_path)
      assert_equal true, page.evaluate_script('window.listingRequests[0].readingBody')
      TransferLocalJob.perform_now(transfer)

      wait_for_listing_request_count(2)
      assert_listing_requests([destination_path, destination_path], [true, false])
      settle_listing_request(1, 'forward')
      assert_current_path(destination_path, wait: MAX_WAIT)
      assert_selector 'tbody a', exact_text: 'report.txt', wait: MAX_WAIT
      settle_listing_request(0, 'resolveEmpty')
      assert_selector 'tbody a', exact_text: 'report.txt'
      assert_listing_idle
    end
  ensure
    TransferLocalJob.queue_adapter = original_adapter
    Transfer.transfers.delete(transfer) if transfer
  end

  test 'only the latest navigation or refresh owns the listing and spinner' do
    Dir.mktmpdir do |dir|
      first = File.join(dir, 'first')
      last = File.join(dir, 'last')
      FileUtils.mkdir_p([first, last])
      FileUtils.touch(File.join(first, 'first.txt'))
      FileUtils.touch(File.join(last, 'last.txt'))

      visit files_url(dir)
      find('tbody a', exact_text: 'first')
      history_length = page.evaluate_script('history.length')
      first_path = files_path(first)
      last_path = files_path(last)
      install_listing_request_gate
      page.execute_script(<<~JS, first_path, last_path)
        const listing = $('#directory-contents');
        listing.trigger('goto', { path: arguments[0] });
        listing.trigger('goto', { path: arguments[1] });
        listing.trigger('reloadTable');
        listing.trigger('reloadTable');
      JS

      assert_listing_requests([first_path, last_path, last_path, last_path], [true, true, true, false])
      assert_current_path(files_path(dir))
      assert_listing_loading

      # A late failure must neither report an error nor hide the active spinner.
      settle_listing_request(0, 'reject')
      assert_no_selector '.alert-danger'
      assert_listing_loading
      assert_current_path(files_path(dir))

      # A late success must not commit navigation or clear the active spinner.
      settle_listing_request(1, 'resolveEmpty')
      assert_current_path(files_path(dir))
      assert_listing_loading
      assert_equal history_length, page.evaluate_script('history.length')

      settle_listing_request(3, 'forward')
      assert_current_path(last_path, wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'last.txt', wait: MAX_WAIT)
      assert_listing_idle
      assert_equal last, page.evaluate_script('history.state.currentDirectory')
      assert_equal history_length + 1, page.evaluate_script('history.length')

      # Even after the latest request has finished, obsolete failures are silent.
      settle_listing_request(2, 'reject')
      assert_no_selector '.alert-danger'
      assert_selector('tbody a', exact_text: 'last.txt')
      assert_current_path(last_path)
      assert_listing_idle
    end
  end

  test 'a failed navigation clears pending state so a refresh uses the committed directory' do
    Dir.mktmpdir do |dir|
      destination = File.join(dir, 'dest')
      FileUtils.mkdir_p(destination)
      FileUtils.touch(File.join(dir, 'original.txt'))

      visit files_url(dir)
      find('tbody a', exact_text: 'original.txt')
      original_path = files_path(dir)
      destination_path = files_path(destination)
      history_length = page.evaluate_script('history.length')
      install_listing_request_gate
      page.execute_script("$('#directory-contents').trigger('goto', { path: arguments[0] });", destination_path)
      assert_listing_requests([destination_path], [false])
      assert_listing_loading

      settle_listing_request(0, 'reject')
      assert_selector '.alert-danger', text: 'synthetic listing failure', count: 1
      assert_listing_idle
      assert_current_path(original_path)
      assert_equal dir, page.evaluate_script('history.state.currentDirectory')
      assert_equal history_length, page.evaluate_script('history.length')
      assert_selector('tbody a', exact_text: 'original.txt')

      FileUtils.touch(File.join(dir, 'new.txt'))
      page.execute_script("$('#directory-contents').trigger('reloadTable');")
      assert_listing_requests([destination_path, original_path], [false, false])
      assert_listing_loading
      settle_listing_request(1, 'forward')
      assert_listing_idle
      assert_current_path(original_path)
      assert_selector('tbody a', exact_text: 'original.txt')
      assert_selector('tbody a', exact_text: 'new.txt')
      assert_equal history_length, page.evaluate_script('history.length')
      assert_selector '.alert-danger', count: 1
    end
  end

  test 'a listing superseded during JSON parsing cannot replace the new directory' do
    Dir.mktmpdir do |dir|
      destination = File.join(dir, 'dest')
      FileUtils.mkdir_p(destination)
      FileUtils.touch(File.join(destination, 'copied.txt'))

      visit files_url(dir)
      find('tbody a', exact_text: 'dest')
      destination_path = files_path(destination)
      install_listing_request_gate(hold_first_body: true)
      page.evaluate_async_script(<<~JS, destination_path)
        $('#directory-contents').trigger('goto', { path: arguments[0] });
        setTimeout(arguments[arguments.length - 1], 0);
      JS
      assert_equal true, page.evaluate_script('window.listingRequests[0].readingBody')
      assert_listing_requests([destination_path], [false])
      assert_listing_loading

      page.execute_script("$('#directory-contents').trigger('reloadTable');")
      assert_listing_requests([destination_path, destination_path], [true, false])
      settle_listing_request(1, 'forward')
      assert_current_path(destination_path, wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'copied.txt', wait: MAX_WAIT)
      assert_listing_idle

      settle_listing_request(0, 'resolveEmpty')
      assert_current_path(destination_path)
      assert_selector('tbody a', exact_text: 'copied.txt')
      assert_listing_idle
      assert_no_selector '.alert-danger'
    end
  end

  test 'failed browser back discards stale selections and refresh recovers the directory' do
    Dir.mktmpdir do |dir|
      child = File.join(dir, 'child')
      Dir.mkdir(child)
      FileUtils.touch([File.join(dir, 'parent.txt'), File.join(child, 'child.txt')])
      visit files_url(dir)
      find('tbody a', exact_text: 'child').click
      find('tbody a', exact_text: 'child.txt').ancestor('tr').find('input[type=checkbox]').click
      assert_selector 'tbody tr.selected'
      install_listing_request_gate

      page.execute_script('history.back();')
      wait_for_listing_request_count(1)
      assert_current_path(files_path(dir))
      assert_equal 0, page.evaluate_script("$('#directory-contents').DataTable().rows({ selected: true }).count()")
      settle_listing_request(0, 'reject')
      assert_selector '.alert-danger', text: 'synthetic listing failure'
      assert_listing_idle
      assert_equal 0, page.evaluate_script("$('#directory-contents').DataTable().rows().count()")
      assert_no_selector '#directory-contents .delete-file', visible: :all

      find('#refresh-btn').click
      wait_for_listing_request_count(2)
      settle_listing_request(1, 'forward')
      assert_selector 'tbody a', exact_text: 'parent.txt'
      assert_no_selector 'tbody a', exact_text: 'child.txt'
      assert_selector '#path-breadcrumbs li'
      assert_equal dir, page.evaluate_script('history.state.currentDirectory')
    end
  end

  test 'browser back and forward supersede pending directory navigation' do
    Dir.mktmpdir do |dir|
      first = File.join(dir, 'first')
      last = File.join(dir, 'last')
      FileUtils.mkdir_p([first, last])
      FileUtils.touch(File.join(first, 'first.txt'))
      FileUtils.touch(File.join(last, 'last.txt'))
      FileUtils.touch(File.join(dir, 'original.txt'))

      visit files_url(dir)
      find('tbody a', exact_text: 'first').click
      first_path = files_path(first)
      last_path = files_path(last)
      original_path = files_path(dir)
      assert_current_path(first_path, wait: MAX_WAIT)
      assert_selector('tbody a', exact_text: 'first.txt', wait: MAX_WAIT)
      history_length = page.evaluate_script('history.length')
      install_listing_request_gate
      page.execute_script("$('#directory-contents').trigger('goto', { path: arguments[0] });", last_path)
      assert_listing_requests([last_path], [false])

      page.execute_script('history.back();')
      wait_for_listing_request_count(2)
      assert_current_path(original_path)
      assert_listing_requests([last_path, original_path], [true, false])

      page.execute_script('history.forward();')
      wait_for_listing_request_count(3)
      assert_current_path(first_path)
      assert_listing_requests([last_path, original_path, first_path], [true, true, false])

      settle_listing_request(0, 'resolveEmpty')
      settle_listing_request(1, 'reject')
      assert_listing_loading
      assert_no_selector '.alert-danger'
      assert_current_path(first_path)

      settle_listing_request(2, 'forward')
      assert_selector('tbody a', exact_text: 'first.txt', wait: MAX_WAIT)
      assert_listing_idle
      assert_current_path(first_path)
      assert_equal first, page.evaluate_script('history.state.currentDirectory')
      assert_equal history_length, page.evaluate_script('history.length')
    end
  end

  # Gate listing requests in the browser so response ordering is deterministic.
  # The synthetic promises intentionally ignore AbortSignal: aborting the fetch
  # must not be the only protection against a late response or rejection.
  private def install_listing_request_gate(hold_first_body: false)
    page.execute_script(<<~JS, hold_first_body)
      const holdFirstBody = arguments[0];
      const originalFetch = window.fetch;
      window.listingRequests = [];
      window.fetch = (url, options) => {
        if (options?.headers?.Accept !== 'application/json') {
          return originalFetch(url, options);
        }

        const parsedUrl = new URL(url, location.href);
        const request = {
          path: parsedUrl.pathname + parsedUrl.search,
          signal: options.signal,
          readingBody: false
        };
        const first = window.listingRequests.length === 0;
        window.listingRequests.push(request);
        const emptyListing = {
          files: [], path: request.path, url: request.path,
          shell_dropdown_html: '', breadcrumbs_html: ''
        };
        const response = (json) => ({ ok: true, headers: new Headers(), json });

        if (holdFirstBody && first) {
          const body = new Promise(resolve => {
            request.resolveEmpty = () => resolve(emptyListing);
          });
          return Promise.resolve(response(() => {
            request.readingBody = true;
            return body;
          }));
        }

        return new Promise((resolve, reject) => {
          request.forward = () => resolve(originalFetch(url, options));
          request.resolveEmpty = () => resolve(response(async () => emptyListing));
          request.reject = () => reject(new Error('synthetic listing failure'));
        });
      };
    JS
  end

  private def assert_listing_requests(paths, aborted)
    assert_equal paths, page.evaluate_script('window.listingRequests.map(request => request.path)')
    assert_equal aborted, page.evaluate_script('window.listingRequests.map(request => request.signal?.aborted ?? null)')
  end

  private def settle_listing_request(index, action)
    page.evaluate_async_script(<<~JS, index, action)
      window.listingRequests[arguments[0]][arguments[1]]();
      // A new task runs after the synthetic response's promise chain drains.
      setTimeout(arguments[arguments.length - 1], 0);
    JS
  end

  private def wait_for_listing_request_count(count)
    Selenium::WebDriver::Wait.new(timeout: MAX_WAIT, message: "Expected #{count} listing requests").until do
      page.evaluate_script('window.listingRequests.length') == count
    end
  end

  private def assert_listing_loading
    assert_selector '#tloading_spinner:not(.d-none)', visible: :all
    assert_selector '#directory-contents.d-none', visible: :all
  end

  private def assert_listing_idle
    assert_selector '#tloading_spinner.d-none', visible: :all, wait: MAX_WAIT
    assert_selector '#directory-contents:not(.d-none)', visible: :all
  end

  test 'copying empty directories' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      FileUtils.mkdir_p("#{dir}/src/dir/one/two")

      visit files_url(dir)
      find('tbody a', exact_text: 'src').ancestor('tr').click

      find('#copy-move-btn').click
      visit files_url("#{dir}/dest")
      find('#clipboard-copy-to-dir').click

      # now step through all the empty directories and see they're there.
      visit files_url("#{dir}/dest")
      find('tbody a', exact_text: 'src', wait: MAX_WAIT)

      visit files_url("#{dir}/dest/src")
      find('tbody a', exact_text: 'dir')

      visit files_url("#{dir}/dest/src/dir")
      find('tbody a', exact_text: 'one')

      visit files_url("#{dir}/dest/src/dir/one")
      find('tbody a', exact_text: 'two')

      visit files_url("#{dir}/dest/src/dir/one/two")
      # one row: No data available in table
      assert_selector('#directory-contents tbody tr', count: 1)

      # just to be sure, check the actual file system
      dest = Pathname.new("#{dir}/dest/src/dir/one/two")
      assert(dest.exist?)
      assert(dest.directory?)
      assert(dest.empty?)
    end
  end

  test 'copying symlinks' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      `touch #{dir}/src/real_file`
      `ln -s #{dir}/src/real_file #{dir}/src/link`
      `ln -s #{Rails.root} #{dir}/src/linked_dir`

      visit files_url(dir)
      find('a', exact_text: 'src').ancestor('tr').find('input[type="checkbox"]').click
      find('#copy-move-btn').click

      visit files_url("#{dir}/dest")
      # one row: No data available in table
      assert_selector '#directory-contents tbody tr', count: 1
      find('#clipboard-copy-to-dir').click

      # src directory is copied
      find('tbody a', exact_text: 'src', wait: MAX_WAIT)

      # and has real file and the symlinks
      visit files_url("#{dir}/dest/src")
      assert_selector '#directory-contents tbody tr', count: 3
      find('tbody a', exact_text: 'real_file', wait: MAX_WAIT)
      find('tbody a', exact_text: 'link', wait: MAX_WAIT)
      find('tbody a[data-type="d"]', exact_text: 'linked_dir', wait: MAX_WAIT)

      # the symlinks are copied as a symlinks and they still point to the same realpath
      sym_file = Pathname.new("#{dir}/dest/src/link")
      sym_dir = Pathname.new("#{dir}/dest/src/linked_dir")
      assert(sym_file.symlink?)
      assert(sym_dir.symlink?)
      assert_equal("#{dir}/src/real_file", sym_file.realpath.to_s)
      assert_equal(Rails.root.to_s, sym_dir.realpath.to_s)
      assert(Pathname.new("#{dir}/dest/src/real_file").file?)
    end
  end

  # similar to the test above, but the symlink is outside of the
  # allowlist. it gets copied, but does not show in the ui.
  test 'copying symlinked files outside of allowlist' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_ALLOWLIST_PATH: dir }) do
        outside_dir = Rails.root.realpath
        outside_file = outside_dir.join('Gemfile')
        FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
        FileUtils.touch("#{dir}/src/real_file")
        File.symlink(outside_file, "#{dir}/src/link")
        File.symlink(outside_dir, "#{dir}/src/linked_dir")

        visit files_url(dir)
        find('a', exact_text: 'src').ancestor('tr').find('input[type="checkbox"]').click
        find('#copy-move-btn').click

        visit files_url("#{dir}/dest")
        # one row: No data available in table
        assert_selector '#directory-contents tbody tr', count: 1
        find('#clipboard-copy-to-dir').click

        # src directory is copied
        find('tbody a', exact_text: 'src', wait: MAX_WAIT)

        # but it only shows the real file (no symlinks)
        visit files_url("#{dir}/dest/src")
        assert_selector '#directory-contents tbody tr', count: 1
        find('tbody a', exact_text: 'real_file', wait: MAX_WAIT)

        # the symlink is copied as a symlink as points to the the file outside the allowlist
        sym = Pathname.new("#{dir}/dest/src/link")
        assert(sym.symlink?)
        assert_equal(outside_file, sym.realpath)
        assert(Pathname.new("#{dir}/dest/src/real_file").file?)

        sym = Pathname.new("#{dir}/dest/src/linked_dir")
        assert(sym.symlink?)
        assert_equal(outside_dir, sym.realpath)
      end
    end
  end

  test 'copying  relative symlinks' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(["#{dir}/src", "#{dir}/dest"])
      `mkdir -p #{dir}/src/real_dir`
      `touch #{dir}/src/real_file`
      `cd #{dir}/src; ln -s real_file link`
      `cd #{dir}/src; ln -s real_dir linked_dir`

      visit files_url(dir)
      find('a', exact_text: 'src').ancestor('tr').find('input[type="checkbox"]').click
      find('#copy-move-btn').click

      visit files_url("#{dir}/dest")
      # one row: No data available in table
      assert_selector('#directory-contents tbody tr', count: 1)
      find('#clipboard-copy-to-dir').click

      # src directory is copied
      find('tbody a', exact_text: 'src', wait: MAX_WAIT)
      visit files_url("#{dir}/dest/src")

      # assert_selector('#directory-contents tbody tr', count: 4)
      find('tbody a', exact_text: 'real_dir', wait: MAX_WAIT)
      find('tbody a', exact_text: 'real_file', wait: MAX_WAIT)
      find('tbody a', exact_text: 'link', wait: MAX_WAIT)
      find('tbody a', exact_text: 'linked_dir', wait: MAX_WAIT)

      sym_file = Pathname.new("#{dir}/dest/src/link")
      sym_dir = Pathname.new("#{dir}/dest/src/linked_dir")
      assert(sym_file.symlink?)
      assert(sym_dir.symlink?)
      assert_equal('real_file', sym_file.readlink.to_s)
      assert_equal('real_dir', sym_dir.readlink.to_s)
    end
  end

  test 'rename file' do
    Dir.mktmpdir do |dir|
      FileUtils.touch File.join(dir, 'foo.txt')

      visit files_url(dir)
      tr = find('a', exact_text: 'foo.txt').ancestor('tr')
      tr.find('button.dropdown-toggle').click
      tr.find('.rename-file').click
      assert page.evaluate_script('document.activeElement === document.getElementById("files_input_modal_input")')

      # rename dialog input
      find('#files_input_modal_input').set('bar.txt')
      find('#files_input_modal_ok_button').click

      assert_selector('tbody a', exact_text: 'bar.txt')
      assert File.file? File.join(dir, 'bar.txt')
    end
  end

  test 'moving files' do
    Dir.mktmpdir do |dir|
      # copy to dest/app
      src = File.join(dir, 'app')
      dest = File.join(dir, 'dest')
      FileUtils.mkpath dest

      `cp -r #{Rails.root.join('app')} #{src}`

      # select dir to move
      visit files_url(dir)
      find('tbody a', exact_text: 'app').ancestor('tr').click
      find('#copy-move-btn').click

      # move to new location
      visit files_url(dest)
      find('#clipboard-move-to-dir').click
      find('tbody a', exact_text: 'app', wait: MAX_WAIT)

      # verify contents moved
      assert_equal '', `diff -rq #{File.join(dest, 'app')} #{Rails.root.join('app')}`.strip,
                   'failed to mv app and all contents'

      # verify original does not exist
      refute File.directory?(src)
    end
  end

  test 'removing files' do
    Dir.mktmpdir do |dir|
      # copy to dest/app
      src = File.join(dir, 'app')
      single_file = File.join(dir, 'single_file')
      `cp -r #{Rails.root.join('app')} #{src}`
      `touch #{single_file}`

      assert File.directory?(src)
      assert File.file?(single_file)

      # select dir to move
      visit files_url(dir)
      find('tbody a', exact_text: 'app').ancestor('tr').check
      find('tbody a', exact_text: 'single_file').ancestor('tr').check
      accept_alert do
        find('#delete-btn').click
      end

      # verify app dir deleted according to UI
      assert_no_selector 'tbody a', exact_text: 'app', wait: 10
      assert_no_selector 'tbody a', exact_text: 'single_file', wait: 10

      # The completed transfer fades out after four seconds. Include hidden
      # status so synchronization does not depend on catching that window.
      assert_selector(
        '.transfers-status span',
        text: '100% remove files',
        count: 1,
        visible: :all,
        wait: MAX_WAIT
      )

      # verify app dir & single_file were actually deleted
      refute(File.exist?(src), Dir.children(dir))
      refute(File.exist?(single_file), Dir.children(dir))
    end
  end

  test 'copy a dangling link from its row without enabling move or download' do
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      dest = root.join('dest').tap(&:mkdir)
      link = root.join('broken &amp; link')
      link.make_symlink('missing')
      visit files_url(dir)
      row = find('tbody span.name', exact_text: link.basename.to_s).ancestor('tr')
      row.find('button.actions-btn').click
      row.find('.copy-symlink').click
      assert_selector '#clipboard-copy-to-dir'
      assert_no_selector '#clipboard-move-to-dir'
      find('tbody a', exact_text: 'dest').click
      assert_current_path(files_path(dest.to_s), wait: MAX_WAIT)
      find('#clipboard-copy-to-dir').click
      assert_selector 'tbody span.name', exact_text: link.basename.to_s, wait: MAX_WAIT
      assert_equal 'missing', dest.join(link.basename).readlink.to_s
      assert_equal 'missing', link.readlink.to_s
    end
  end

  test 'deleting a dangling symlink uses the literal name from its Files row' do
    Dir.mktmpdir do |dir|
      name = 'broken &amp; link'
      link = Pathname.new(dir).join(name)
      link.make_symlink('missing')
      file = link.dirname.join('broken & link')
      file.write('keep')

      visit files_url(dir)
      row = find('tbody span.name', exact_text: name).ancestor('tr')
      assert_selector('tbody [title="Broken symbolic link"]')
      assert row.has_selector?('input.file-select:disabled')
      find('#select_all').click
      assert_no_selector('tbody tr.selected .name', exact_text: name)

      row.find('button.actions-btn').click
      assert row.has_selector?('.dropdown-item', count: 2)
      assert row.has_selector?('.copy-symlink')
      accept_confirm("Are you sure you want to delete the files: #{name}") { row.find('.delete-file').click }

      assert_no_selector('tbody .name', exact_text: name)
      refute_predicate link, :symlink?
      assert_equal 'keep', file.read
    end
  end

  test 'uploading files' do
    Dir.mktmpdir do |dir|
      FileUtils.mkpath File.join(dir, 'foo')

      visit files_url(dir)
      find('#upload-btn').click

      find('.uppy-Dashboard-AddFiles', wait: MAX_WAIT)

      src_file = 'test/fixtures/files/upload/osc-logo.png'
      attach_file 'files[]', src_file, visible: false, match: :first
      find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click
      find('tbody a', exact_text: File.basename(src_file), wait: MAX_WAIT)
      assert File.exist?(File.join(dir, File.basename(src_file)))

      find('tbody a', exact_text: 'foo').click
      # Need to wait until we're in the new directory before clicking upload
      assert_no_selector 'tbody a', exact_text: 'foo', wait: MAX_WAIT

      find('#upload-btn').click
      find('.uppy-Dashboard-AddFiles', wait: MAX_WAIT)

      src_file = 'test/fixtures/files/upload/hello-world.c'
      attach_file 'files[]', src_file, visible: false, match: :first
      find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click
      find('tbody a', exact_text: 'hello-world.c', wait: MAX_WAIT)
    end
  end

  test 'failed uploads show server error message' do
    Dir.mktmpdir do |dir|
      dir = Pathname.new(dir)
      unwritable_dir = dir.join('unwritable')
      unwritable_dir.mkdir
      `chmod -w #{unwritable_dir}`

      visit files_url(unwritable_dir)
      find('#upload-btn').click
      find('.uppy-Dashboard-AddFiles', wait: MAX_WAIT)

      src_file = 'test/fixtures/files/upload/hello-world.c'
      attach_file 'files[]', src_file, visible: false, match: :first
      find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click

      error_message = nil
      Selenium::WebDriver::Wait.new(timeout: MAX_WAIT).until do
        error_message = page.evaluate_script(<<~JS)
          document.querySelector('.uppy-Dashboard-Item-errorDetails')?.getAttribute('aria-label')
        JS
        error_message.present?
      end
      page.execute_script('window.__changedElements = []')

      assert_match(/Permission denied/, error_message)
    end
  end

  def assert_overwrite_buttons
    assert_selector('.uppy-StatusBar-actions #safe-upload-btn.uppy-StatusBar-actionBtn--upload', text: 'Upload New Files')
    assert_selector('.uppy-StatusBar-actions .uppy-StatusBar-actionBtn--upload-danger', text: 'Upload and Overwrite')
    assert_selector('.uppy-StatusBar-actions span', text: 'Duplicate files identified. Uploading these files will overwrite existing content.')
  end

  # Wait for the upload result using one timeout for modal closure and file contents.
  def assert_upload_complete(expected_contents, wait: MAX_WAIT)
    page.document.synchronize(wait) do
      page.document.assert_no_selector('.uppy-Dashboard--modal', visible: true, wait: 0)
      observed = expected_contents.keys.to_h do |path|
        [path, File.file?(path) ? File.read(path) : nil]
      end
      # Capybara retries ExpectationNotMet, but not Minitest assertions.
      # A content mismatch may be temporary while the upload completes.
      unless observed == expected_contents
        raise Capybara::ExpectationNotMet,
              "Expected uploaded contents #{expected_contents.inspect}; observed #{observed.inspect}"
      end
    end
  rescue Capybara::ExpectationNotMet => e
    # Report an exhausted retry as a test assertion failure, not an error.
    flunk e.message
  end

  test 'uploading duplicate files' do
    with_upload_fixture_directory do |dir|
      File.stubs(:umask).returns(18) # ensure default umask is 644
      upload_dir = File.join(dir, 'upload')

      src_file = "#{dir}/original/testfile.sh"
      replacement_file = "#{dir}/replacement/testfile.sh"
      upload_file = "#{upload_dir}/testfile.sh"
      FileUtils.mkdir_p([upload_dir, File.dirname(src_file), File.dirname(replacement_file)])
      initial_content = "here some initial content\n"
      replacement_content = "#{initial_content}and some more content\n"
      File.write(src_file, initial_content)
      File.write(replacement_file, replacement_content)

      visit files_url(upload_dir)
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')

      attach_file 'files[]', src_file, visible: false, match: :first
      within('.uppy-Dashboard--modal', visible: true) do
        find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click
      end
      assert_upload_complete({ upload_file => initial_content })
      assert_selector('tbody a', exact_text: File.basename(src_file))
      assert_equal(33_188, File.stat(upload_file).mode) # default 644

      # now change the permissions and verify
      File.chmod(0o755, upload_file)
      assert_equal(33_261, File.stat(upload_file).mode) # now 755

      # Use a fresh file with the same name so the browser selects new contents.
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      attach_file 'files[]', replacement_file, visible: false, match: :first
      assert_selector(".uppy-Dashboard-Item-name[title='#{File.basename(src_file)}']")
      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2")
      assert_overwrite_buttons

      within('.uppy-Dashboard--modal', visible: true) do
        click_on('Upload and Overwrite')
      end
      assert_upload_complete({ upload_file => replacement_content })
      assert_selector('tbody a', exact_text: File.basename(src_file))

      # and it's still there, now with new content and it keeps the 755 permissions
      assert_equal 33_261, File.stat(upload_file).mode # still 755
    end
  end

  test 'uploading duplicate files without overwriting' do
    Dir.mktmpdir do |dir|
      File.stubs(:umask).returns(18) # ensure default umask is 644
      upload_dir = File.join(dir, 'upload')
      FileUtils.mkpath(upload_dir)

      src_file = "#{dir}/testfile.sh"
      new_file = "#{dir}/newfile.sh"
      upload_file = "#{upload_dir}/testfile.sh"
      new_upload_file = "#{upload_dir}/newfile.sh"

      `echo 'here some initial content' > #{src_file}`
      `echo 'here some new content' > #{new_file}`

      visit files_url(upload_dir)
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')

      attach_file 'files[]', src_file, visible: false, match: :first
      find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click
      assert_selector('tbody a', exact_text: File.basename(src_file))
      assert File.exist?(upload_file)
      assert_equal File.read(src_file), File.read(upload_file)
      assert_equal(33_188, File.stat(upload_file).mode) # default 644

      # now change the permissions and verify
      `chmod 755 #{upload_file}`
      assert_equal(33_261, File.stat(upload_file).mode) # now 755

      # add something more to the original file
      `echo 'and some more content' >> #{src_file}`

      # save original file content
      original_content = File.read(upload_file)

      # upload the file again
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      attach_file 'files[]', src_file, visible: false, match: :first
      click_on('Add more')
      # Even though we attach to the hidden input, we need to shift focus from 'Add more' before the next contrast check
      click_on('browse files')
      assert_selector('.uppy-Dashboard-AddFiles')
      attach_file 'files[]', new_file, visible: false, match: :first
      assert_selector(".uppy-Dashboard-Item-name[title='#{File.basename(src_file)}']")
      assert_selector(".uppy-Dashboard-Item-name[title='#{File.basename(new_file)}']")
      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2", count: 1)
      assert_overwrite_buttons

      click_on('Upload New Files')
      assert_selector('tbody a', exact_text: File.basename(src_file))
      assert_selector('tbody a', exact_text: File.basename(new_file))

      # and it's still there, with content and mode unchanged
      assert File.exist?(upload_file)
      assert_equal original_content, File.read(upload_file)
      assert_equal File.stat(upload_file).mode, 33_261 # still 755

      # and the new file now exists
      assert File.exist?(new_upload_file)
      assert_equal File.read(new_file), File.read(new_upload_file)
    end
  end

  test 'uploading duplicate files and removing overwrites manually' do
    Dir.mktmpdir do |dir|
      upload_dir = File.join(dir, 'upload')
      FileUtils.mkpath(upload_dir)

      src_file = "#{dir}/testfile.sh"
      new_file = "#{dir}/newfile.sh"
      upload_file = "#{upload_dir}/testfile.sh"
      new_upload_file = "#{upload_dir}/newfile.sh"

      `echo 'here some initial content' > #{src_file}`
      `echo 'here some new content' > #{new_file}`

      visit files_url(upload_dir)
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')

      attach_file 'files[]', src_file, visible: false, match: :first
      find('.uppy-StatusBar-actionBtn--upload', wait: MAX_WAIT).click
      assert_selector('tbody a', exact_text: File.basename(src_file))
      assert File.exist?(upload_file)
      assert_equal File.read(src_file), File.read(upload_file)

      # add something more to the original file
      `echo 'and some more content' >> #{src_file}`

      # save original file content
      original_content = File.read(upload_file)

      # upload the file again
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      attach_file 'files[]', src_file, visible: false, match: :first
      assert_selector(".uppy-Dashboard-Item-name[title='#{File.basename(src_file)}']")
      click_on('Add more')
      # Even though we attach to the hidden input, we need to shift focus from 'Add more' before the next contrast check
      click_on('browse files')
      attach_file 'files[]', new_file, visible: false, match: :first
      assert_selector(".uppy-Dashboard-Item-name[title='#{File.basename(new_file)}']")
      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2", count: 1)
      assert_overwrite_buttons
      find('.uppy-Dashboard-Item.bg-danger .uppy-Dashboard-Item-action--remove').click

      # after the duplicate file is removed, things return to normal
      refute_selector(".uppy-Dashboard-Item-name[title='#{File.basename(src_file)}']")
      refute_selector('.uppy-Dashboard-Item.bg-danger')
      refute_selector('#safe-upload-btn')
      refute_selector('.uppy-StatusBar-actionBtn--upload-danger')
      refute_selector('.uppy-StatusBar-actions span')

      click_on('Upload 1 file')

      assert_selector('tbody a', exact_text: File.basename(src_file))
      assert_selector('tbody a', exact_text: File.basename(new_file))

      # and it's still there, with content and mode unchanged
      assert File.exist?(upload_file)
      assert_equal original_content, File.read(upload_file)

      # and the new file now exists
      assert File.exist?(new_upload_file)
      assert_equal File.read(new_file), File.read(new_upload_file)
    end
  end
  
  # The following scripts are required when uploading directories
  SWAP_FILE_INPUT_SCRIPT = <<~HEREDOC
    const inputsWrapper = document.querySelector('.uppy-Dashboard-AddFiles');
    const fileInput = inputsWrapper.querySelector('input:not([webkitdirectory])');
    const dirInput = inputsWrapper.querySelector('[webkitdirectory]');
    inputsWrapper.insertBefore(dirInput, fileInput);
  HEREDOC

  RESET_FILE_INPUT_SCRIPT = <<~HEREDOC
    const inputsWrapper = document.querySelector('.uppy-Dashboard-AddFiles');
    const fileInput = inputsWrapper.querySelector('input:not([webkitdirectory])');
    const dirInput = inputsWrapper.querySelector('[webkitdirectory]');
    inputsWrapper.insertBefore(fileInput, dirInput);
  HEREDOC

  test 'uploading duplicate files within directories' do
    with_upload_fixture_directory do |dir|
      upload_dir = File.join(dir, 'upload')
      FileUtils.mkpath(upload_dir)

      src_dir = "#{dir}/testdir"

      target_dir = "#{upload_dir}/testdir"

      Dir.mkdir(src_dir)
      src_file_1 = "#{src_dir}/test1.sh"
      src_file_2 = "#{src_dir}/test2.sh"
      src_file_3 = "#{src_dir}/test3.sh"
      src_file_4 = "#{src_dir}/test4.sh"
      src_file_5 = "#{src_dir}/test5.sh"

      src_files = [src_file_1, src_file_2, src_file_3, src_file_4, src_file_5]
      src_files.each_with_index do |file, index|
        File.write(file, "some content in file #{index + 1}\n")
      end
      initial_contents = src_files.to_h { |file| [File.join(target_dir, File.basename(file)), File.read(file)] }

      visit files_url(upload_dir)
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')

      # in order to find the directory input, we have to swap so that it is first in the DOM
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', src_dir, visible: false, match: :first
      within('.uppy-Dashboard--modal', visible: true) do
        click_on('Upload 5 files')
      end
      assert_upload_complete(initial_contents)

      assert_selector('tbody a', exact_text: File.basename(src_dir))
      click_on(File.basename(src_dir))
      src_files.each do |file|
        assert_selector('tbody a', exact_text: File.basename(file))
      end

      # Delete one file so we can re-upload it later
      deleted_file = src_file_3
      find('tbody a', exact_text: File.basename(deleted_file)).ancestor('tr').check
      accept_alert do
        find('#delete-btn').click
      end
      refute_selector('tbody a', exact_text: File.basename(deleted_file))

      click_on(File.basename(upload_dir))
      assert_selector('tbody a', exact_text: File.basename(target_dir))

      # add new content to each file
      src_files.each do |file|
        File.write(file, " and some new content too!\n", mode: 'a')
      end
      # Only the missing file gets new contents; existing files must stay unchanged.
      safe_upload_contents = initial_contents.merge(
        File.join(target_dir, File.basename(deleted_file)) => File.read(deleted_file)
      )

      # upload the directory again
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', src_dir, visible: false, match: :first

      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2", count: 4)
      assert_selector(".uppy-Dashboard-Item:not(.bg-danger)", count: 1)
      assert_overwrite_buttons

      within('.uppy-Dashboard--modal', visible: true) do
        click_on('Upload New Files')
      end
      assert_upload_complete(safe_upload_contents)
      assert_selector('tbody a', exact_text: File.basename(src_dir))

      # repeat the process but overwrite this time
      src_files.each do |file|
        File.write(file, " and some even newer content!\n", mode: 'a')
      end
      overwrite_contents = src_files.to_h { |file| [File.join(target_dir, File.basename(file)), File.read(file)] }

      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', src_dir, visible: false, match: :first
      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2", count: 5)
      assert_overwrite_buttons

      within('.uppy-Dashboard--modal', visible: true) do
        click_on('Upload and Overwrite')
      end
      assert_upload_complete(overwrite_contents)
      assert_selector('tbody a', exact_text: File.basename(src_dir))
      click_on(File.basename(src_dir))
      src_files.each do |file|
        assert_selector('tbody a', exact_text: File.basename(file))
      end
    end
  end

  test 'uppy count remains accurate after overwrite warning' do
    Dir.mktmpdir do |dir|
      upload_dir = File.join(dir, 'upload')
      FileUtils.mkpath(upload_dir)

      src_dir = "#{dir}/testdir"

      target_dir = "#{upload_dir}/testdir"

      Dir.mkdir(src_dir)
      src_file_1 = "#{src_dir}/test1.sh"
      src_file_2 = "#{src_dir}/test2.sh"
      src_file_3 = "#{src_dir}/test3.sh"
      src_file_4 = "#{src_dir}/test4.sh"
      src_file_5 = "#{src_dir}/test5.sh"

      src_files = [src_file_1, src_file_2, src_file_3, src_file_4, src_file_5]
      src_files.each_with_index do |file, index|
        File.write(file, "some content in file #{index + 1}\n")
      end

      visit files_url(upload_dir)
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')

      # in order to find the directory input, we have to swap so that it is first in the DOM
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', src_dir, visible: false, match: :first
      click_on('Upload 5 files')

      assert_selector('tbody a', exact_text: File.basename(src_dir))
      click_on(File.basename(src_dir))
      src_files.each do |file|
        assert_selector('tbody a', exact_text: File.basename(file))
        target_path = File.join(target_dir, File.basename(file))
        assert File.exist?(target_path)
        assert_equal File.read(file), File.read(target_path)
      end
      
      # delete all but one file
      saved_file = src_file_3
      src_files.each do |file|
        if file != saved_file
          find('tbody a', exact_text: File.basename(file)).ancestor('tr').check
        end
      end
      accept_alert do
        find('#delete-btn').click
      end

      src_files.each do |file|
        if file != saved_file
          refute_selector('tbody a', exact_text: File.basename(file))
        else
          assert_selector('tbody a', exact_text: File.basename(file))
        end
      end

      # reupload and check overwrite warning
      click_on(File.basename(upload_dir))
      assert_selector('tbody a', exact_text: File.basename(target_dir))
      find('#upload-btn').click
      assert_selector('.uppy-Dashboard-AddFiles')
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', src_dir, visible: false, match: :first

      assert_selector(".uppy-Dashboard-Item.bg-danger.rounded.p-2", count: 1)
      assert_selector(".uppy-Dashboard-Item:not(.bg-danger)", count: 4)
      assert_overwrite_buttons

      # remove overwrite file and check buttons again
      find('.uppy-Dashboard-Item.bg-danger .uppy-Dashboard-Item-action--remove').click
      refute_selector(".uppy-Dashboard-Item-name[title='#{File.basename(saved_file)}']")
      refute_selector('.uppy-Dashboard-Item.bg-danger')
      refute_selector('#safe-upload-btn')
      refute_selector('.uppy-StatusBar-actionBtn--upload-danger')
      refute_selector('.uppy-StatusBar-actions span')
      assert_selector('.uppy-StatusBar-actionBtn--upload', exact_text: 'Upload 4 files')

      # count remains accurate when removing files
      find('.uppy-Dashboard-Item .uppy-Dashboard-Item-action--remove', match: :first).click
      assert_selector('.uppy-StatusBar-actionBtn--upload', exact_text: 'Upload 3 files')     
      find('.uppy-Dashboard-Item .uppy-Dashboard-Item-action--remove', match: :first).click
      assert_selector('.uppy-StatusBar-actionBtn--upload', exact_text: 'Upload 2 files')

      # count remains accurate when adding files
      new_file = "#{dir}/newfile.sh"
      `echo 'some content in this file' > #{new_file}`
      click_on('Add more')
      # Even though we attach to the hidden input, we need to shift focus from 'Add more' before the next contrast check
      click_on('browse files')
      assert_selector('.uppy-Dashboard-AddFiles')
      # have to swap back to add a file
      page.execute_script(RESET_FILE_INPUT_SCRIPT)
      attach_file 'files[]', new_file, visible: false, match: :first
      assert_selector('.uppy-StatusBar-actionBtn--upload', exact_text: 'Upload 3 files')

      # count remains accurate when adding directories
      new_dir = "#{dir}/testdir/subdir"
      Dir.mkdir(new_dir)
      new_file_1 = "#{new_dir}/file1"
      new_file_2 = "#{new_dir}/file2"
      new_file_3 = "#{new_dir}/file3"
      `echo 'new content in subdir file 1' > #{new_file_1}`
      `echo 'new content in subdir file 2' > #{new_file_2}`
      `echo 'new content in subdir file 3' > #{new_file_3}`
      click_on('Add more')
      # Even though we attach to the hidden input, we need to shift focus from 'Add more' before the next contrast check
      click_on('browse files')
      assert_selector('.uppy-Dashboard-AddFiles')
      page.execute_script(SWAP_FILE_INPUT_SCRIPT)
      attach_file 'files[]', new_dir, visible: false, match: :first
      assert_selector('.uppy-StatusBar-actionBtn--upload', text: 'Upload 6 files')

      # verify upload since we're here
      click_on('Upload 6 files')
      assert_selector('tbody a', exact_text: File.basename(new_file))
      click_on(File.basename(src_dir))
      assert_selector('tbody a', count: 3)
      click_on(File.basename(upload_dir))
      click_on(File.basename(new_dir))
      assert_selector('tbody a', count: 3)
    end
  end

  test 'changing directory' do
    visit files_url(Rails.root.to_s)
    assert_selector('tbody a', exact_text: 'app')
    assert_selector('tbody a', exact_text: 'config')

    find('#goto-btn').click
    assert page.evaluate_script('document.activeElement === document.getElementById("files_input_modal_input")')
    find('#files_input_modal_input').set(Rails.root.join('app'))
    find('#files_input_modal_ok_button').click
    assert_selector('tbody a', exact_text: 'helpers')
    assert_selector('tbody a', exact_text: 'controllers')

    find('#goto-btn').click
    find('#files_input_modal_input').set(Rails.root.to_s)
    find('#files_input_modal_ok_button').click
    assert_selector('tbody a', exact_text: 'app')
    assert_selector('tbody a', exact_text: 'config')
  end

  test 'window.onpopstate does not overwrite browser state' do
    visit files_url(Rails.root.to_s)
    find('tbody a', exact_text: 'app').click
    find('tbody a', exact_text: 'apps').click
    assert_selector('tbody a', exact_text: 'ood_app.rb')

    page.driver.go_back
    assert_selector('tbody a', exact_text: 'assets')

    page.driver.go_back
    assert_selector('tbody a', exact_text: 'app')
    assert_selector('tbody a', exact_text: 'config')

    page.driver.go_forward
    assert_selector('tbody a', exact_text: 'apps')
    assert_selector('tbody a', exact_text: 'assets')
  end

  test 'edit file' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      file = File.join(dir, 'foo.txt')
      FileUtils.touch file

      visit files_url(dir)

      tr = find('a', exact_text: File.basename(file)).ancestor('tr')
      tr.find('button.dropdown-toggle').click
      tr.find('.edit-file').click
      find('#editor').click
      find('textarea.ace_text-input', visible: false).send_keys('foobar')

      find('#save-button').click

      assert_selector('#save-button.file-saved')
      assert_equal 'foobar', File.read(file)
    end
  end

  # Verify the larger default without overriding a user's saved font size.
  test 'file editor defaults to 14px and preserves font size preferences' do
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |directory|
      file_path = File.join(directory, 'foo.txt')
      FileUtils.touch(file_path)

      visit(files_url(directory))

      file_row = find('a', exact_text: File.basename(file_path)).ancestor('tr')
      file_row.find('button.dropdown-toggle').click
      file_row.find('.edit-file').click

      assert_selector(:select, 'Font Size', selected: '14px')
      assert_selector('#editor', style: { 'font-size' => '14px' })

      select('12px', from: 'Font Size')
      assert_selector('#editor', style: { 'font-size' => '12px' })

      page.refresh

      assert_selector(:select, 'Font Size', selected: '12px')
      assert_selector('#editor', style: { 'font-size' => '12px' })
    end
  end

  def open_editor(filename)
    row = find('a', exact_text: filename).ancestor('tr')
    row.find('button.dropdown-toggle').click
    row.find('.edit-file').click
  end

  # evaluate_script prefixes the script with `return`, so this has to be one expression.
  def editor_mode_id
    page.evaluate_script(<<~JS)
      (function() {
        var editorElement = document.querySelector('#editor');
        var editor = editorElement && editorElement.env && editorElement.env.editor;
        return editor ? editor.session.getMode().$id : null;
      })()
    JS
  end

  def assert_editor_mode(mode_name)
    Selenium::WebDriver::Wait.new(timeout: MAX_WAIT).until do
      editor_mode_id == "ace/mode/#{mode_name}"
    end
    assert_selector("#mode option[value='#{mode_name}']:checked")
  end

  test 'edit file sets syntax mode from the file extension' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'foo.sh'), "foobar\n")

      visit files_url(dir)
      open_editor('foo.sh')

      assert_editor_mode('sh')
      assert_selector('#save-button:disabled')
    end
  end

  test 'edit file keeps the preferred mode for an unknown extension' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'job.out'), "foobar\n")
      File.write(File.join(dir, 'foo.sh'), "foobar\n")
      File.write(File.join(dir, 'notes.txt'), "foobar\n")

      visit files_url(dir)
      open_editor('job.out')
      select 'Python', from: 'mode'
      assert_editor_mode('python')

      visit files_url(dir)
      open_editor('foo.sh')
      assert_editor_mode('sh')

      visit files_url(dir)
      open_editor('notes.txt')
      assert_editor_mode('text')

      visit files_url(dir)
      open_editor('job.out')
      assert_editor_mode('python')
    end
  end

  test 'file editor reports errors' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))
    File.stubs(:write).raises(StandardError.new('File could not be accessed'))
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'foo.txt')
      FileUtils.touch file

      visit files_url(dir)

      tr = find('a', exact_text: File.basename(file)).ancestor('tr')
      tr.find('button.dropdown-toggle').click
      tr.find('.edit-file').click
      find('#editor').click
      find('textarea.ace_text-input', visible: false).send_keys('foobar')

      accept_alert("An error occurred attempting to save this file!\nFile could not be accessed") do
        # assert_selector is here as there are no other assertions in this test
        # only implicit find and accept_alert that will error if they can't find or accept
        assert_selector('#save-button')
        find('#save-button').click
      end
    end
  end

  test 'uppy localization' do
    with_modified_env(FILE_UPLOAD_MAX: '10') do
      Dir.mktmpdir do |dir|
        # No localization (default)
        visit files_url(dir)
        find('#upload-btn').click
        assert_selector('.uppy-Dashboard-AddFiles')

        src_file = 'test/fixtures/files/upload/osc-logo.png'
        attach_file 'files[]', src_file, visible: false, match: :first

        assert_selector('.uppy.uppy-Informer', text: /osc-logo.png exceeds [\w ]+ size of 10 B/)

        # Temporarily add localization for max upload size error
        en = { :dashboard => { :uppy => { :strings => { :exceedsSize => 'custom error, %{file}, %{size}' } } } }
        I18n.backend.store_translations(:en, en)

        visit files_url(dir)
        find('#upload-btn').click
        assert_selector('.uppy-Dashboard-AddFiles')

        src_file = 'test/fixtures/files/upload/osc-logo.png'
        attach_file 'files[]', src_file, visible: false, match: :first

        assert_selector('.uppy.uppy-Informer', text: 'custom error, osc-logo.png, 10 B')

        I18n.backend.reload!
        # Clear browser logs
        page.driver.browser.logs.get(:browser)
      end
    end
  end

  test 'symlinked directories' do
    Dir.mktmpdir do |dir|
      `cd #{dir}; mkdir -p #{dir} real_dir`
      `cd #{dir}; touch #{dir} real_dir/real_file`
      `cd #{dir}; ln -s real_dir linked_dir`

      visit files_url(dir)

      find('tbody a', exact_text: 'real_dir')
      find('tbody a', exact_text: 'linked_dir')
      assert_selector('tbody span[title="directory"]', count: 2)

      # click the symlink
      find('tbody a', exact_text: 'linked_dir').click

      find('tbody a', exact_text: 'real_file', wait: MAX_WAIT)
      assert_selector('tbody span[title="file"]', count: 1)
    end
  end

  test 'symlinked files outside of allowlist' do
    Dir.mktmpdir do |dir|
      allowed_dir = "#{dir}/allowed"
      with_modified_env({ OOD_ALLOWLIST_PATH: allowed_dir }) do
        `mkdir -p #{allowed_dir}`
        `mkdir -p #{allowed_dir}/some_dir`
        `touch #{allowed_dir}/some_file`

        `mkdir -p #{dir}/not_allowed`
        `ln -s #{dir}/not_allowed #{allowed_dir}/symlinked_dir`

        visit files_url(allowed_dir)

        # 3 things are actually in the directory
        assert_equal(3, Dir.children(allowed_dir).size)

        # but only 2 things are shown in the UI (symlinked_dir is missing)
        find('tbody a', exact_text: 'some_dir')
        find('tbody a', exact_text: 'some_file')
        assert_selector('tbody span[title="directory"]', count: 1)
        assert_selector('tbody span[title="file"]', count: 1)
      end
    end
  end

  test 'can download hidden files and directories' do
    zip_file = DOWNLOAD_DIRECTORY.join('test_dir.zip')
    File.delete(zip_file) if File.exist?(zip_file)

    Dir.mktmpdir do |dir|
      dir_to_dl = "#{dir}/test_dir"
      `mkdir -p #{dir_to_dl}/first_level_dir`
      `mkdir #{dir_to_dl}/.first_level_hidden_dir`
      `echo 'abc123' > #{dir_to_dl}/real_file`
      `echo 'abc123' > #{dir_to_dl}/first_level_dir/.second_level_hidden_file`
      `echo 'abc123' > #{dir_to_dl}/first_level_dir/second_level_real_file`
      `echo 'abc123' > #{dir_to_dl}/.first_level_hidden_dir/.another_second_level_hidden_file`
      `echo 'abc123' > #{dir_to_dl}/.first_level_hidden_dir/another_second_level_real_file`

      visit files_url(dir)
      find('tbody a', exact_text: 'test_dir').ancestor('tr').click
      click_on('Download')

      Selenium::WebDriver::Wait.new(timeout: MAX_WAIT, message: "Timed out waiting for a valid ZIP at #{zip_file}").until do
        File.exist?(zip_file) && system('unzip', '-t', zip_file.to_s, out: File::NULL, err: File::NULL)
      end

      # unzip all the files you downloaded into a new tmp directory and iterate
      # though them. Verify that the file you downloaded exists in the original tmpdir 'dir'.
      Dir.mktmpdir do |unzip_tmp_dir|
        `cd #{unzip_tmp_dir}; unzip #{zip_file}`
        Dir.glob("#{dir_to_dl}/**/*", File::FNM_DOTMATCH).reject do |file_to_dl|
          ['.', '..'].freeze.include?(File.basename(file_to_dl))

          # get the relative path
        end.map do |path_to_dl|
          path_to_dl.gsub(dir_to_dl, '').delete_prefix('/')

          # now combine the relative path with the new unzipped directory and verify that
          # the file exists in the unzipped directory
        end.each do |relative_path_to_dl|
          assert(File.exist?("#{unzip_tmp_dir}/#{relative_path_to_dl}"), "#{relative_path_to_dl} was not downloaded!")
        end
      end

      File.delete(zip_file) if File.exist?(zip_file)
    end
  end

  test 'cannot download directories that are too large' do
    with_modified_env({OOD_DOWNLOAD_DIR_MAX: '100'}) do
      zip_file = DOWNLOAD_DIRECTORY.join('dir_to_download.zip')
      File.delete(zip_file) if File.exist?(zip_file)

      Dir.mktmpdir do |dir|
        dir_size = 101
        PosixFile.any_instance.stubs(:calculate_directory_size)
          .returns(dir_size)
        Open3.stubs(:capture3).returns(["#{dir_size} #{dir} 
          \n #{dir_size} total", "", exit_success])

        dir_to_dl = "#{dir}/dir_to_download"
        `mkdir -p #{dir_to_dl}`
        `echo 'abc123' > #{dir_to_dl}/real_file`

        visit files_url(dir)
        find('tbody a', exact_text: 'dir_to_download').ancestor('tr').click

        click_on('Download')
        alert_text = "Error while downloading: #{I18n.t('dashboard.files_directory_too_large', download_directory_size_limit: '100')}"
        assert_selector '.alert-danger span', text: alert_text
        refute(File.exist?(zip_file), "#{zip_file} was downloaded despite being too large")
      end
    end
  end

  test 'can download files' do
    new_file = DOWNLOAD_DIRECTORY.join('file_to_download')
    File.delete(new_file) if File.exist?(new_file)

    Dir.mktmpdir do |dir|
      `echo 'some content' > #{dir}/file_to_download`

      visit files_url(dir)
      find('tbody a', exact_text: 'file_to_download').ancestor('tr').click
      click_on('Download')
      sleep 5
      assert(File.exist?(new_file), "#{new_file} was not downloaded")
    end
  end

  test 'cannot open or download files that are too large' do
    with_modified_env({OOD_DOWNLOAD_FILE_MAX: '116'}) do
      new_file = DOWNLOAD_DIRECTORY.join('file_to_download')
      File.delete(new_file) if File.exist?(new_file)

      Dir.mktmpdir do |dir|
        content = 'some content '*9 # produces 117 Bytes of text
        `echo '#{content}' > #{dir}/file_to_download`

        visit files_url(dir)
        find('tbody a', exact_text: 'file_to_download').click
        assert_selector('.alert-danger', text: I18n.t('dashboard.files_file_too_large', download_file_size_limit: '116'))
        find('.alert-danger button.btn-close').click
        refute_selector('.alert-danger')

        find('tbody a', exact_text: 'file_to_download').ancestor('tr').click
        click_on('Download')
        assert_selector('.alert-danger', text: I18n.t('dashboard.files_file_too_large', download_file_size_limit: '116'))
        refute(File.exist?(new_file), "#{new_file} was downloaded despite being too large")
      end
    end
  end

  test 'cannot download files outside of allowlist' do
    zip_file = DOWNLOAD_DIRECTORY.join('allowed.zip')
    File.delete(zip_file) if File.exist?(zip_file)

    Dir.mktmpdir do |dir|
      browse_dir = File.join(dir, 'browse')
      allowed_dir = File.join(browse_dir, 'allowed')
      outside_dir = File.join(dir, 'outside')
      with_modified_env({ OOD_ALLOWLIST_PATH: browse_dir }) do
        FileUtils.mkdir_p([File.join(allowed_dir, 'real_directory'), outside_dir])
        FileUtils.touch(File.join(allowed_dir, 'real_file'))
        FileUtils.touch(File.join(allowed_dir, 'real_directory', 'other_real_file'))
        outside_file = File.join(outside_dir, 'outside.txt')
        FileUtils.touch(outside_file)
        File.symlink(outside_file, File.join(allowed_dir, 'sym_linked_file'))
        File.symlink(outside_dir, File.join(allowed_dir, 'sym_linked_directory'))

        visit files_url(browse_dir)
        find('tbody a', exact_text: 'allowed').ancestor('tr').click
        click_on('Download')

        Selenium::WebDriver::Wait.new(timeout: MAX_WAIT, message: "Timed out waiting for a valid ZIP at #{zip_file}").until do
          File.file?(zip_file) && system('unzip', '-t', zip_file.to_s, out: File::NULL, err: File::NULL)
        end

        Dir.mktmpdir do |unzip_tmp_dir|
          `cd #{unzip_tmp_dir}; unzip #{zip_file}`
          assert(File.exist?("#{unzip_tmp_dir}/real_directory"))
          assert(File.directory?("#{unzip_tmp_dir}/real_directory"))
          assert(File.exist?("#{unzip_tmp_dir}/real_directory/other_real_file"))
          assert(File.exist?("#{unzip_tmp_dir}/real_file"))

          refute(File.exist?("#{unzip_tmp_dir}/sym_linked_file"))
          refute(File.exist?("#{unzip_tmp_dir}/sym_linked_directory"))
        end
      end
    end

    File.delete(zip_file) if File.exist?(zip_file)
  end

  test 'favorite paths outside allowlist do not show up' do
    Dir.mktmpdir do |dir|
      allowed_dir = "#{dir}/allowed_dir"
      not_allowed_dir = "#{dir}/not_allowed_dir"
      with_modified_env({ OOD_ALLOWLIST_PATH: allowed_dir }) do
        `mkdir -p #{allowed_dir}`
        `touch #{allowed_dir}/test_file.txt`
        `mkdir -p #{not_allowed_dir}`
        `touch #{not_allowed_dir}/test_file.txt`
        favorites = [FavoritePath.new(allowed_dir), FavoritePath.new(not_allowed_dir)]
        OodFilesApp.stubs(:candidate_favorite_paths).returns(favorites)

        visit files_url(allowed_dir)
        assert_selector('#favorites li', count: 2)
      end
    end
  end

  test 'handles files with non utf-8 characters' do
    Dir.mktmpdir do |dir|
      prefix = [255, 1, 2, 3].pack('C*')
      bad_file = "#{prefix}-test.txt"
      `touch #{dir}/#{bad_file}`
      `touch #{dir}/good_file.txt`

      visit files_url(dir)

      # only 1 file and it's the good one.
      assert_selector('tbody a', count: 1)
      find('tbody a', exact_text: 'good_file.txt')
    end
  end

  test 'actions dropdown shows expected links for files and directories' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      file = 'readable.txt'
      nested = 'subdir'
      FileUtils.touch(File.join(dir, file))
      FileUtils.mkdir_p(File.join(dir, nested))

      visit files_url(dir)

      file_row = find('tbody a', exact_text: file).ancestor('tr')
      file_row.find('button.dropdown-toggle').click
      file_links = file_row.all('td > div.btn-group > ul > li > a').map(&:text)

      dir_row = find('tbody a', exact_text: nested).ancestor('tr')
      dir_row.find('button.dropdown-toggle').click
      dir_links = dir_row.all('td > div.btn-group > ul > li > a').map(&:text)

      assert_equal(['View', 'Edit', 'Rename', 'Download', 'Delete'], file_links)
      assert_equal(['Rename', 'Download', 'Favorite', 'Delete'], dir_links)
    end
  end
  
  test 'unreadable files and fifos are not downloadable' do
    Dir.mktmpdir do |dir|
      cant_read = 'cant_read.txt'
      fifo = 'fifo'

      `touch #{dir}/#{cant_read}`
      `chmod 000 #{dir}/#{cant_read}`
      `mkfifo #{dir}/#{fifo}`

      visit files_url(dir)

      fifo_row = find('tbody span', exact_text: fifo).ancestor('tr')
      cant_read_row = find('tbody span', exact_text: cant_read).ancestor('tr')

      fifo_row.find('button.dropdown-toggle').click
      fifo_links = fifo_row.all('td > div.btn-group > ul > li > a').map(&:text)

      cant_read_row.find('button.dropdown-toggle').click
      cant_read_links = cant_read_row.all('td > div.btn-group > ul > li > a').map(&:text)

      # NOTE: download, view, and edit are not an expected links.
      expected_links = ['Rename', 'Delete']

      assert_equal(expected_links, fifo_links)
      assert_equal(expected_links, cant_read_links)
    end
  end

  test 'block devices are not downloadable' do
    visit files_url('/dev')

    null_row = find('tbody span', exact_text: 'null').ancestor('tr')
    null_row.find('button.dropdown-toggle').click
    null_links = null_row.all('td > div.btn-group > ul > li > a').map(&:text)

    # NOTE: download, view, and edit are not an expected links.
    expected_links = ['Rename', 'Delete']

    assert_equal(expected_links, null_links)
  end

  test 'download button is disabled when non-downloadable item is checked' do
    Dir.mktmpdir do |dir|
      cant_read = 'cant_read.txt'
      can_read = 'can_read.txt'

      `touch #{dir}/#{can_read}`
      `touch #{dir}/#{cant_read}`
      `chmod 000 #{dir}/#{cant_read}`

      visit files_url(dir)

      can_read_row = find('tbody a', exact_text: can_read).ancestor('tr')
      cant_read_row = find('tbody span', exact_text: cant_read).ancestor('tr')

      can_read_row.find('input[type="checkbox"]').check

      refute find('#download-btn').disabled?

      cant_read_row.find('input[type="checkbox"]').check

      assert find('#download-btn').disabled?
    end
  end

  test 'download button is re-enabled when non-downloadable item is unchecked' do
    Dir.mktmpdir do |dir|
      cant_read = 'cant_read.txt'

      `touch #{dir}/#{cant_read}`
      `chmod 000 #{dir}/#{cant_read}`

      visit files_url(dir)

      cant_read_row = find('tbody span', exact_text: cant_read).ancestor('tr')
      cant_read_row.find('input[type="checkbox"]').check
      assert find('#download-btn').disabled?

      cant_read_row.find('input[type="checkbox"]').uncheck
      refute find('#download-btn').disabled?
    end
  end

  test 'download button is NOT re-enabled until ALL non-downloadable files are unchecked' do
    Dir.mktmpdir do |dir|
      cant_read1 = 'cant_read1.txt'
      cant_read2 = 'cant_read2.txt'

      `touch #{dir}/#{cant_read1}`
      `touch #{dir}/#{cant_read2}`
      `chmod 000 #{dir}/#{cant_read1}`
      `chmod 000 #{dir}/#{cant_read2}`

      visit files_url(dir)

      cant_read1_row = find('tbody span', exact_text: cant_read1).ancestor('tr')
      cant_read2_row = find('tbody span', exact_text: cant_read2).ancestor('tr')

      cant_read1_row.find('input[type="checkbox"]').check
      assert find('#download-btn').disabled?

      cant_read2_row.find('input[type="checkbox"]').check
      assert find('#download-btn').disabled?

      cant_read1_row.find('input[type="checkbox"]').uncheck
      assert find('#download-btn').disabled?

      cant_read2_row.find('input[type="checkbox"]').uncheck
      refute find('#download-btn').disabled?
    end
  end

  test 'allowlist errors flash' do
    with_modified_env({ OOD_ALLOWLIST_PATH: Rails.root.to_s }) do
      visit(files_url(Rails.root))

      alerts = all('.alert')
      assert(alerts.empty?)

      find('#goto-btn').click
      find('#files_input_modal_input').set('/etc')
      find('#files_input_modal_ok_button').click

      alerts = all('.alert')
      refute(alerts.empty?)
      assert_equal(1, alerts.size)

      alert_text = find('.alert > span').text
      assert_equal('/etc does not have an ancestor directory specified in ALLOWLIST_PATH', alert_text)
    end
  end

  test 'files have hrefs when download is enabled' do
    visit(files_url(Rails.root))
    find('#show-dotfiles').click
    files = Dir.children(Rails.root).reject { |f| Pathname.new(f).directory? }

    file_elements = find_all('[data-type="f"]')

    # all files are shown in the table.
    assert_equal(files.size, file_elements.size)

    # all the HTML elements have hrefs.
    assert(file_elements.all? { |e| !e[:href].nil? })
  end

  test 'files do not have hrefs when download is enabled' do
    with_modified_env({ OOD_DOWNLOAD_ENABLED: 'false' }) do
      visit(files_url(Rails.root))
      find('#show-dotfiles').click
      files = Dir.children(Rails.root).reject { |f| Pathname.new(f).directory? }

      file_elements = find_all('[data-type="f"]')

      # all files are shown in the table.
      assert_equal(files.size, file_elements.size)

      # none of the HTML elements have hrefs.
      assert(file_elements.all? { |e| e[:href].nil? })

      assert_selector('tr a.dropdown-item', visible: false) # rename links still exist
      # delete and rename links don't point anywhere
      all('tr .dropdown-menu a', visible: false).each do |link|
        assert(link[:href].end_with?('#'), "#{link.text(:all)} link was served with downloads disabled")
      end
    end
  end

  test 'filenames are correctly escaped' do
    bad_fname = '<img src=1 onerror=alert(\"hello\")>'
    `touch "tmp/#{bad_fname}"`
    visit(files_url("#{Rails.root}/tmp"))

    # innerHTML returns escaped text, i.e., '&lt;' not '<'.
    actual_text = find('tbody a', text: 'onerror')[:innerHTML]

    assert_equal('&lt;img src=1 onerror=alert("hello")&gt;', actual_text)
  end

  test 'filenames with # are url-escaped' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      name = '#foo.txt#'
      FileUtils.touch(File.join(dir, name))

      visit files_url(dir)

      row = find('tbody a', exact_text: name).ancestor('tr')

      row.find('button.dropdown-toggle').click
      href = row.find('a.edit-file')[:href]

      assert_includes href, '%23'
      refute_includes href, '#'
    end
  end

  test 'filenames with spaces in path are url-escaped once for edit' do
    OodAppkit.stubs(:files).returns(OodAppkit::Urls::Files.new(title: 'Files', base_url: '/files'))
    OodAppkit.stubs(:editor).returns(OodAppkit::Urls::Editor.new(title: 'Editor', base_url: '/files'))

    Dir.mktmpdir do |dir|
      spaced_dir = File.join(dir, 'A B')
      FileUtils.mkdir_p(spaced_dir)
      name = 'test'
      FileUtils.touch(File.join(spaced_dir, name))

      visit files_url(spaced_dir)

      row = find('tbody a', exact_text: name).ancestor('tr')

      row.find('button.dropdown-toggle').click
      href = row.find('a.edit-file')[:href]

      assert_includes href, '%20'
      refute_includes href, '%2520'
    end
  end
  
  test 'will not render HTML files by default' do
    data = <<-HEREDOC
    <html>
      <body><h1>hello world</h1></body>
      <script>window.alert('hello world');</script>
    </html>
    HEREDOC

    src_file = "#{Rails.root}/tmp/file.html"
    FileUtils.rm(src_file) if File.exist?(src_file)
    File.write(src_file, data)

    visit(files_url("#{Rails.root}/tmp"))

    find('tbody a', exact_text: 'file.html').click
    assert_equal(current_path, files_path("#{Rails.root}/tmp/file.html"))

    # there's no need to confirm the javascript window.alert, because it's
    # not rendered as HTML, only test. There is no <h1> or <script> elements
    assert_no_selector('h1')
    assert_no_selector('script')
    assert_equal(data.chomp, find('pre').text.chomp)
  end

  test 'will render HTML when configured to do so' do
    with_modified_env({ OOD_UNSAFE_RENDER_HTML: 'true' }) do
      data = <<-HEREDOC
      <html>
        <body><h1>hello world</h1></body>
        <script>window.alert('hello world');</script>
      </html>
      HEREDOC

      src_file = "#{Rails.root}/tmp/file.html"
      FileUtils.rm(src_file) if File.exist?(src_file)
      File.write(src_file, data)

      dest_file = DOWNLOAD_DIRECTORY.join('file.html')
      FileUtils.rm(dest_file) if File.exist?(dest_file)

      visit(files_url("#{Rails.root}/tmp"))

      # note that there's no accept_alert block in the previous test.
      accept_alert 'hello world' do
        find('tbody a', exact_text: 'file.html').click
      end

      assert_equal(current_path, files_path("#{Rails.root}/tmp/file.html"))
      assert_equal('hello world', find('h1').text)
    end
  end

  test 'send to target feature sends selected files' do
    stub_user_configuration(
      {
        files_select_target: {
          endpoint: '/pun/sys/passenger_app',
          label: 'Send to App',
          icon: 'fas://paper-plane',
          title: 'Send selected files to the external application',
          expiration: 10
        }
      }
    )

    token_value = 'test-token-12345'

    # Visit files app with token parameter
    visit files_url(Rails.root.to_s, files_select_target_token: token_value)

    # Verify button is present and enabled
    button = find('#send_to_target_btn')
    assert button.present?
    refute button.disabled?

    # Select manifest.yml file
    find('tbody a', exact_text: 'manifest.yml').ancestor('tr').find('input[type="checkbox"]').click

    # Select config directory
    find('tbody a', exact_text: 'config').ancestor('tr').find('input[type="checkbox"]').click

    # Verify two items are selected
    assert_selector '.selected', count: 2

    # Mock window.fetch to capture the request
    page.execute_script(<<~JS)
      window.fetchRequests = [];
      window.originalFetch = window.fetch;
      window.fetch = function(url, options) {
        window.fetchRequests.push({ url: url, options: options });
        return Promise.resolve({
          ok: true,
          json: () => Promise.resolve({})
        });
      };
    JS

    # Click send to target button
    button.click

    # Wait for the fetch request to complete
    sleep 1

    # Verify fetch was called
    fetch_requests = page.evaluate_script('window.fetchRequests')
    assert_equal 1, fetch_requests.length, 'Expected exactly one fetch request'

    request = fetch_requests[0]
    assert_equal '/pun/sys/passenger_app', request['url']
    assert_equal 'POST', request['options']['method']
    assert_equal 'application/json', request['options']['headers']['Content-Type']

    # Parse the request body
    payload = JSON.parse(request['options']['body'])

    # Verify main fields
    assert_equal token_value, payload['token']
    assert_equal 'fs', payload['filesystem']
    assert_equal Rails.root.to_s, payload['directory']
    assert_equal 2, payload['files'].length

    # Verify file details
    file_names = payload['files'].map { |f| f['name'] }
    assert_includes file_names, 'manifest.yml'
    assert_includes file_names, 'config'

    manifest_file = payload['files'].find { |f| f['name'] == 'manifest.yml' }
    assert_equal "#{Rails.root}/manifest.yml", manifest_file['file_path']
    assert_equal 'f', manifest_file['type']
    assert_equal false, manifest_file['directory']

    config_dir = payload['files'].find { |f| f['name'] == 'config' }
    assert_equal "#{Rails.root}/config", config_dir['file_path']
    assert_equal 'd', config_dir['type']
    assert_equal true, config_dir['directory']

    # Restore original fetch
    page.execute_script('window.fetch = window.originalFetch;')
  end

  test 'file transfer failure displays error and disables spinner' do
    Dir.mktmpdir do |dir|
      FileUtils.touch(File.join(dir, 'foo'))

      visit files_url(dir)

      # Rename file to the same name to trigger alert
      tr = find('a', exact_text: 'foo').ancestor('tr')
      tr.find('button.dropdown-toggle').click
      tr.find('.rename-file').click
      assert page.evaluate_script('document.activeElement === document.getElementById("files_input_modal_input")')
      find('#files_input_modal_input').set('foo')
      find('#files_input_modal_ok_button').click

      assert_selector '.alert-danger', wait: MAX_WAIT
      assert_no_selector '#full_page_spinner', visible: true, wait: MAX_WAIT

      alert_text = "Error occurred when attempting to rename file: these files already exist: #{dir}/foo"
      assert_selector '.alert-danger span', text: alert_text

      # Close alert modal
      find('.alert-danger button').click

      assert_no_selector '.alert-danger', visible: true
    end
  end
end
