# frozen_string_literal: true

require 'application_system_test_case'

# Tests /projects URL and the associated code paths
class ProjectManagerTest < ApplicationSystemTestCase
  def setup
    stub_clusters
    stub_user
    stub_sacctmgr
    stub_scontrol
    stub_du
    stub_sinfo

    # Stub Time.now for created_at field
    @expected_now = 1_679_943_564
    Time.stubs(:now).returns(Time.at(@expected_now))
  end

  def setup_project(root_dir, override_project_dir = nil)
    OodAppkit.stubs(:dataroot).returns(Pathname.new(root_dir))

    proj = 'test-project'
    desc = 'test-description'
    icon = 'fas://arrow-right'
    visit projects_path
    click_on I18n.t('dashboard.jobs_create_blank_project')
    find('#project_name').set(proj)
    find('#project_directory').set(override_project_dir) if override_project_dir
    find('#project_description').set(desc)
    find('#product_icon_select').set(icon)
    click_on 'Save'

    project_element = find('.project-card')
    project_id = project_element[:id]

    project_dir = override_project_dir || "#{root_dir}/projects/#{project_id}"
    `echo 'some_other_command' > #{project_dir}/my_cool_script.sh`
    `echo 'hostname' > #{project_dir}/my_cooler_script.bash`

    project_id
  end

  def setup_launcher(project_id)
    visit project_path(project_id)
    click_on 'New Launcher'
    title = 'the launcher title'
    find('#launcher_title').set(title)
    click_on 'Save'

    launcher_element = find('#launcher_list .launcher-title', exact_text: title).ancestor('div.list-group-item')
    launcher_element[:id].gsub('launcher_', '')
  end

  def add_account(project_id, launcher_id, save: true)
    visit project_path(project_id)
    edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
    find("[href='#{edit_launcher_path}']").click

    # now add 'auto_accounts'
    click_on('Add new option')
    select('Account', from: 'add_new_field_select')
    click_on(I18n.t('dashboard.add'))
    click_on(I18n.t('dashboard.save')) if save
  end

  def add_bc_num_hours(project_id, launcher_id)
    visit project_path(project_id)
    edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
    find("[href='#{edit_launcher_path}']").click

    # now add 'bc_num_hours'
    click_on('Add new option')
    select('Hours', from: 'add_new_field_select')
    click_on(I18n.t('dashboard.add'))
    fill_in('launcher_bc_num_hours', with: 1)
    click_on(I18n.t('dashboard.save'))
  end

  def add_queues(project_id, launcher_id, save: true)
    visit project_path(project_id)
    edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
    find("[href='#{edit_launcher_path}']").click

    find('#add_new_field_button').click
    select('Queues', from: 'add_new_field_select')
    find('[data-new-field-action="add"]').click
    find('#save_launcher_edit').click if save
  end

  def add_auto_environment_variable(_project_id, _launcher_id, save: true)
    # now add 'auto_environment_variable'
    click_on('Add new option')
    select('Environment Variable', from: 'add_new_field_select')
    click_on(I18n.t('dashboard.add'))
  end

  def launcher_option_style(ele, opt)
    find("#launcher_#{ele} option[value='#{opt}']")['style'].to_s
  end

  test 'create a new project on fs and display the table entry' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)

      assert_selector '.alert-success', text: 'Project successfully created!'
      assert_selector "[href='/projects/#{project_id}']", text: 'Test Project'
      assert File.directory? File.join("#{dir}/projects", project_id)
    end
  end

  test 'creates .ondemand directory with project' do
    Dir.mktmpdir do |dir|
      CurrentUser.stubs(:home).returns(Pathname.new(dir).parent.to_s)
      project_id = setup_project(dir)
      ondemand_dir = File.join("#{dir}/projects", project_id, '.ondemand')
      assert File.directory? ondemand_dir
      stats = File.stat ondemand_dir
      assert_equal 0o040700, stats.mode
      exp_children = %w(launchers workflows job_log.yml manifest.yml)
      assert_equal exp_children.sort, Dir.children(ondemand_dir).sort
      exp_children.each do |child|
        msg = "Path #{child} is not writable"
        assert File.writable?(File.join(ondemand_dir, child))
      end
    end
  end

  test 'shared project creates .ondemand directory with proper permissions' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      ondemand_dir = File.join("#{dir}/projects", project_id, '.ondemand')
      assert File.directory? ondemand_dir
      stats = File.stat ondemand_dir
      assert_equal 0o040770, stats.mode
      exp_children = %w(launchers workflows job_log.yml manifest.yml)
      assert_equal exp_children.sort, Dir.children(ondemand_dir).sort
      assert File.writable?(File.join(ondemand_dir, 'manifest.yml'))
      exp_children.each do |child|
        unless child == 'manifest.yml'
          stats = File.stat(File.join(ondemand_dir, child))
          msg = "Path #{child} exists with incorrect permissions"
          if %w(launchers workflows).include?(child)
            assert_equal 0o040770, stats.mode, msg
          elsif child == 'job_log.yml'
            assert_equal 0o0100660, stats.mode, msg
          end
        end
      end
    end
  end

  test 'creates project overriding project location' do
    Dir.mktmpdir do |dir|
      project_override_dir = File.join(dir, 'dir_override')
      Pathname(project_override_dir).mkpath
      setup_project(dir, project_override_dir)

      assert File.directory?(File.join(project_override_dir.to_s, '.ondemand'))
      assert File.exist?(File.join(project_override_dir.to_s, '.ondemand', 'manifest.yml'))

      # Cleanup to avoid side effects
      accept_confirm do
        click_on 'Delete'
      end
      assert_selector '.alert-success', text: 'Project successfully deleted!'
    end
  end

  test 'project group toggles when path selector sets directory' do
    Dir.mktmpdir do |home_dir|
      Dir.mktmpdir do |other_dir|
        CurrentUser.stubs(:home).returns(home_dir)
  
        visit new_project_path
  
        owner = find('#project_group_owner', visible: :all)
        setgid = find('#project_setgid', visible: :all)
  
        find('#project_directory').set(other_dir)
        refute owner.disabled?
        refute setgid.disabled?
  
        home_path = File.join(home_dir, 'projects')
        execute_script <<~JS
          const tableId = 'project_directory_path_selector_table';
          const key = `${tableId}${window.location.pathname.replaceAll('/', '_')}_last_visited`;
          localStorage.setItem(key, JSON.stringify({ path: #{home_path.to_json}, type: 'd' }));
          document.getElementById('project_directory_path_selector_button').click();
        JS
  
        assert_equal home_path, find('#project_directory').value
        assert_selector('#project_group_owner[disabled]', visible: :all)
        assert_selector('#project_setgid[disabled]', visible: :all)
      end
    end
  end

  test 'delete a project from the fs and ensure no table entry' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      assert File.directory? File.join(dir, 'projects', project_id)

      accept_confirm do
        click_on 'Delete'
      end

      assert_selector '.alert-success', text: 'Project successfully deleted!'
      assert_no_selector "[href='/projects/#{project_id}']", text: 'Test Project'
      assert File.directory? File.join(dir, 'projects', project_id)
      assert_not File.directory? File.join(dir, 'projects', project_id, '.ondemand')
    end
  end

  test 'work in a project' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)

      find("[href='/projects/#{project_id}']").click
      assert_selector 'h1', text: 'Test Project'
      assert_selector '.btn.btn-default', text: 'Back'
    end
  end

  test 'project show should support JSON' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)

      visit project_path(project_id, format: :json)
      json_response = find('body').text
      project_data = JSON.parse(json_response, symbolize_names: true)
      assert_equal project_id, project_data[:id]
      assert_equal 'test-project', project_data[:name]
      assert_equal 'test-description', project_data[:description]
      assert_equal 'fas://arrow-right', project_data[:icon]
      assert_equal "#{dir}/projects/#{project_id}", project_data[:directory]
      assert_equal 2_097_152, project_data[:size]
      assert_equal '2 MB', project_data[:human_size]
    end
  end

  test 'edit a project' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)

      click_on 'Edit'
      assert_current_path(edit_project_path(project_id))
      find('#project_name').set('my-test-project', clear: :backspace)
      click_on 'Save'
      assert_current_path(projects_path)
      assert_selector "[href='/projects/#{project_id}']", text: 'My Test Project'
      click_on 'Edit'
      assert_current_path(edit_project_path(project_id))
      assert_selector 'h1', text: 'Editing: My Test Project'
      assert_equal 'my-test-project', find('#project_name').value
      assert_equal "#{dir}/projects/#{project_id}", find('#project_directory').value
      assert_equal 'test-description', find('#project_description').value
      assert_equal 'arrow-right', find('#product_icon_select').value
      assert_selector '.btn.btn-default', text: 'Back'
    end
  end

  test 'create with invalid icon triggers alert' do
    Dir.mktmpdir do |dir|
      OodAppkit.stubs(:dataroot).returns(Pathname.new(dir))
      proj = 'test-project'
      icon = 'fas://bad&icon8'
      visit projects_path
      click_on I18n.t('dashboard.jobs_create_blank_project')
      find('#project_name').set(proj)
      find('#product_icon_select').set(icon)
      find('input[title="Save project"]').click
      assert_current_path(projects_path)

      assert_selector '.alert-danger', text: I18n.t('dashboard.jobs_project_validation_error')
    end
  end

  test 'update with invalid icon' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      click_on 'Edit'
      find('#product_icon_select').set('fas://bad&icon')
      find('input[title="Save project"]').click
      assert_current_path(project_path(project_id))

      assert_selector '.alert-danger', text: I18n.t('dashboard.jobs_project_validation_error')
    end
  end

  test 'all icons show initially' do
    visit(new_project_path)
    icons = find('#icon_picker_list').all('i')
    assert_equal(990, icons.size)
  end

  test 'searching icons works' do
    visit(new_project_path)
    find('#product_icon_select').set('')
    find('#product_icon_select').set('cog')
    icons = find('#icon_picker_list').all('i')
    assert_equal(4, icons.size)
  end

  test 'project group dropdown respects auto_groups_filter' do
    CurrentUser.instance.stubs(:group_names).returns(%w[domain_users project-a project-b other])
    Configuration.stubs(:auto_groups_filter).returns('^project-')

    visit(new_project_path)
    options = page.all('#project_group_owner option').map(&:value)
    assert_equal(%w[project-a project-b], options)
  end

  test 'all icons show after clearing input field' do
    visit(new_project_path)
    find('#product_icon_select').set('')
    icons = find('#icon_picker_list').all('i')
    assert_equal(990, icons.size)
  end

  def check_icon(cell, type)
    iclass = type == :file ? 'fa-file' : 'fa-folder'
    icon = cell.find('i')
    assert_equal "fa #{iclass}",       icon[:class]
    assert_equal type.to_s.capitalize, cell.find('.visually-hidden').text
  end

  def check_link(link, text, path)
    assert_equal text, link.text
    href = link[:href].split('/')[3..].join('/')
    assert_equal path, "/#{href}"
  end

  def check_top_directory_row(row_data, tmpdir)
    check_icon(row_data[0], :directory)
    link = row_data[1].find('a')
    check_link(link, '..', directory_frame_path(path: "#{tmpdir}/projects"))
    assert_equal 0, row_data[2].all('*').length
    assert_equal '', row_data[3].text
    assert_equal '', row_data[4].text
  end

  def check_files(name, size, project_dir, row_data)
    check_icon(row_data[0], :file)
    link = row_data[1].find('a')
    check_link(link, name, files_path("#{project_dir}/#{name}"))

    actions_cell = row_data[2]
    actions_cell.find('button[data-bs-toggle="dropdown"]').click
    actions_cell.assert_selector('ul.show')
    actions_btns = actions_cell.all('ul.show li a[target="_top"]')
    assert_equal 3, actions_btns.length

    check_link(actions_btns[0], 'View',     files_path("#{project_dir}/#{name}"))
    check_link(actions_btns[1], 'Edit',     OodAppkit.editor.edit(path: "#{project_dir}/#{name}").to_s)
    check_link(actions_btns[2], 'Download', files_path("#{project_dir}/#{name}", download: '1'))
    
    assert_equal 'fas fa-eye',      actions_btns[0].find('i[aria-hidden="true"]')[:class]
    assert_equal 'fas fa-edit',     actions_btns[1].find('i[aria-hidden="true"]')[:class]
    assert_equal 'fas fa-download', actions_btns[2].find('i[aria-hidden="true"]')[:class]

    actions_cell.find('button[data-bs-toggle="dropdown"].show').click

    unless size.nil?
      assert_equal "#{size} B", row_data[3].text
      assert 0 < row_data[4].text.length
    end
  end

  def check_directory_breakpoints
    original_size = page.current_window.size
    frame_selector = '#directory_browser'
    [1027, 576, 500, 350].each do |width|
      page.current_window.resize_to(width, original_size[1])
      max_width = find(frame_selector).rect.width
      selectors = ['h2.justify-content-center', 'div.justify-content-center strong', 'table']
      selectors.each do |selector|
        ele_width = find("#{frame_selector} #{selector}").rect.width
        assert max_width > ele_width, "#{selector} (#{ele_width}px) is wider than container (#{max_width}px) at #{width}px screen width"
      end
    end
    page.current_window.resize_to(*original_size)
  end

  test 'private project directory shows all files' do 
    Dir.mktmpdir do |dir|
      # simulate private project
      CurrentUser.stubs(:home).returns(dir)
      # setup directory
      project_id = setup_project(dir)
      project_dir = "#{dir}/projects/#{project_id}"
      `echo 'sample' > #{project_dir}/data.json`
      `echo '#Title' > #{project_dir}/README.md` 

      visit project_path(project_id)

      # check non-table display elements
      assert_selector('#directory_browser', visible: true)
      assert_selector('h2.justify-content-center', text: "Project Directory:  \n#{project_id}")
      tframe_selector = 'turbo-frame#project_directory'
      assert_selector(tframe_selector, visible: true)
      assert_selector("#{tframe_selector} strong", text: "#{project_dir}")

      # check table
      headers = all("#{tframe_selector} th")
      assert_equal 5,         headers.length
      assert_equal 'Type',    headers[0].find('.visually-hidden').text
      assert_equal 'Name',    headers[1].text
      assert_equal 'Actions', headers[2].find('.visually-hidden').text
      assert_equal 'Size',    headers[3].text
      assert_equal 'Date',    headers[4].text

      rows = all("#{tframe_selector} tbody tr")
      assert_equal 6, rows.length
      check_top_directory_row(rows[0].all('td'), dir)

      row_2_data = rows[1].all('td')
      check_icon(row_2_data[0], :directory)
      row_2_link = row_2_data[1].find('a')
      check_link(row_2_link, '.ondemand', directory_frame_path(path: "#{project_dir}/.ondemand"))
      assert_equal 0,  row_2_data[2].all('*').length
      assert_equal '', row_2_data[3].text
      # this is the real date, so we can only test presence
      assert 0 < row_2_data[4].text.length

      # only variables between files are title and size
      files = {'README.md' => 7, 'data.json' => 7, 'my_cool_script.sh' => 19, 'my_cooler_script.bash' => 9}
      files.each_with_index do |(name, size), index|
        row_data = rows[2 + index].all('td')
        check_files(name, size, project_dir, row_data)
      end

      files_app_btn = find("#{tframe_selector} a[target='_top'].files-button")
      check_link(files_app_btn, 'Open in files app', files_path(project_dir))

      check_directory_breakpoints
    end
  end

  test 'shared project directory displays owner mode' do
    Dir.mktmpdir do |dir|                                                                       
      # setup directory                                                                                                 
      project_id = setup_project(dir)
      project_dir = "#{dir}/projects/#{project_id}"
      `echo 'sample' > #{project_dir}/data.json`
      `echo '#Title' > #{project_dir}/README.md`
      
      File.chmod(0o650, "#{project_dir}/data.json", "#{project_dir}/README.md")

      visit project_path(project_id)
      
      # check non-table display elements                                                                          
      assert_selector('#directory_browser', visible: true)
      assert_selector('h2.justify-content-center', text: "Project Directory:  \n#{project_id}")
      tframe_selector = 'turbo-frame#project_directory'
      assert_selector(tframe_selector, visible: true)
      assert_selector("#{tframe_selector} strong", text: "#{project_dir}")

      # check table
      headers = all("#{tframe_selector} th")
      assert_equal 7,         headers.length
      assert_equal 'Type',    headers[0].find('.visually-hidden').text
      assert_equal 'Name',    headers[1].text
      assert_equal 'Actions', headers[2].find('.visually-hidden').text
      assert_equal 'Size',    headers[3].text
      assert_equal 'Date',    headers[4].text
      assert_equal 'Owner',   headers[5].text
      assert_equal 'Mode',    headers[6].text
      
      rows = all("#{tframe_selector} tbody tr")
      assert_equal 6, rows.length
      check_top_directory_row(rows[0].all('td'), dir)

      row_2_data = rows[1].all('td')
      check_icon(row_2_data[0], :directory)
      row_2_link = row_2_data[1].find('a')
      check_link(row_2_link, '.ondemand', directory_frame_path(path: "#{project_dir}/.ondemand"))
      assert_equal 0,  row_2_data[2].all('*').length
      assert_equal '', row_2_data[3].text
      # this is the real date, so we can only test presence
      assert 0 < row_2_data[4].text.length

      # This time files also vary mode
      files = {'README.md' => [7, 650], 'data.json' => [7, 650], 'my_cool_script.sh' => [19, 644], 'my_cooler_script.bash' => [9, 644]}
      files.each_with_index do |(name, (size, mode)), index|
        row_data = rows[2 + index].all('td')
        check_files(name, size, project_dir, row_data)

        assert_equal CurrentUser.name, row_data[5].text
        assert_equal mode.to_s,        row_data[6].text
      end

      # When screen width decreases, size and date disappear
      original_size = page.current_window.size
      page.current_window.resize_to(1199, original_size[1])

      new_headers = all("#{tframe_selector} th")
      assert_equal 5,         new_headers.length
      assert_equal 'Type',    new_headers[0].find('.visually-hidden').text
      assert_equal 'Name',    new_headers[1].text
      assert_equal 'Actions', new_headers[2].find('.visually-hidden').text
      assert_equal 'Owner',    new_headers[3].text
      assert_equal 'Mode',    new_headers[4].text

      files.each_with_index do |(name, (size, mode)), index|
        row_data = rows[2 + index].all('td')
        check_files(name, nil, project_dir, row_data)

        assert_equal CurrentUser.name, row_data[3].text
        assert_equal mode.to_s,        row_data[4].text
      end
      page.current_window.resize_to(*original_size)
      check_directory_breakpoints
    end
  end

  test 'project directory responds to file permissions' do
    Dir.mktmpdir do |dir|                                                                       
      # setup directory                                                                                                 
      project_id = setup_project(dir)
      project_dir = "#{dir}/projects/#{project_id}"   
      `mkdir #{project_dir}/unreadable`
      `mkdir #{project_dir}/unwritable`
      `echo 'sample' > #{project_dir}/data.json`
      `echo '#Title' > #{project_dir}/README.md`

      File.chmod(0o100, "#{project_dir}/unreadable", "#{project_dir}/data.json")
      File.chmod(0o500, "#{project_dir}/unwritable", "#{project_dir}/README.md")

      visit project_path(project_id)

      # check non-table display elements                                                                          
      assert_selector('#directory_browser', visible: true)
      assert_selector('h2.justify-content-center', text: "Project Directory:  \n#{project_id}")
      tframe_selector = 'turbo-frame#project_directory'
      assert_selector(tframe_selector, visible: true)
      assert_selector("#{tframe_selector} strong", text: "#{project_dir}")

      # just check count since the previous test checks the same header text
      assert_equal 7, all("#{tframe_selector} th").length

      rows = all("#{tframe_selector} tbody tr")
      assert_equal 8, rows.length
    
      # set baseline for readable and writable files
      writable_data = rows[6].all('td')
      check_link(writable_data[1].find('a'), 'my_cool_script.sh', files_path("#{project_dir}/my_cool_script.sh"))

      actions_cell = writable_data[2]
      actions_cell.find('button[data-bs-toggle="dropdown"]').click
      actions_cell.assert_selector('ul.show')
      actions_btns = actions_cell.all('ul.show li a[target="_top"]')
      assert_equal 3, actions_btns.length
  
      check_link(actions_btns[0], 'View',     files_path("#{project_dir}/my_cool_script.sh"))
      check_link(actions_btns[1], 'Edit',     OodAppkit.editor.edit(path: "#{project_dir}/my_cool_script.sh").to_s)
      check_link(actions_btns[2], 'Download', files_path("#{project_dir}/my_cool_script.sh", download: '1'))
      
      assert_equal 'fas fa-eye',      actions_btns[0].find('i[aria-hidden="true"]')[:class]
      assert_equal 'fas fa-edit',     actions_btns[1].find('i[aria-hidden="true"]')[:class]
      assert_equal 'fas fa-download', actions_btns[2].find('i[aria-hidden="true"]')[:class]
  
      actions_cell.find('button[data-bs-toggle="dropdown"].show').click

      # unwritable files don't show edit links
      unwritable_data = rows[4].all('td')
      check_link(unwritable_data[1].find('a'), 'README.md', files_path("#{project_dir}/README.md"))

      unwritable_actions_cell = unwritable_data[2]
      unwritable_actions_cell.find('button[data-bs-toggle="dropdown"]').click
      unwritable_actions_cell.assert_selector('ul.show')
      unwritable_actions_btns = unwritable_actions_cell.all('ul.show li a[target="_top"]')
      assert_equal 2, unwritable_actions_btns.length
  
      check_link(unwritable_actions_btns[0], 'View',     files_path("#{project_dir}/README.md"))
      check_link(unwritable_actions_btns[1], 'Download', files_path("#{project_dir}/README.md", download: '1'))
      
      assert_equal 'fas fa-eye',      unwritable_actions_btns[0].find('i[aria-hidden="true"]')[:class]
      assert_equal 'fas fa-download', unwritable_actions_btns[1].find('i[aria-hidden="true"]')[:class]
  
      unwritable_actions_cell.find('button[data-bs-toggle="dropdown"].show').click

      # unwritable directories still show navigational links
      unwritable_dir_link = rows[3].find('a')
      check_link(unwritable_dir_link, 'unwritable', directory_frame_path(path: "#{project_dir}/unwritable"))

      # unreadable files and directories should not show any links
      {'unreadable' => rows[2], 'data.json' => rows[5]}.each do |name, row| 
        unreadable_data = row.all('td')
        assert_equal 0, unreadable_data[1].all('a').length
        unreadable_data[1].assert_selector('span', text: name)
        unreadable_actions_cell = unreadable_data[2]
        assert_equal 0, unreadable_actions_cell.all('*').length
      end
      # reverse file mode changes for easy deletion
      File.chmod(0o700, "#{project_dir}/unreadable", "#{project_dir}/data.json", "#{project_dir}/unwritable", "#{project_dir}/README.md")
    end
  end

  test 'project directory hides non-navigational links for users with downloads disabled' do 
    with_modified_env({OOD_DOWNLOAD_ENABLED: 'false'}) do
      Dir.mktmpdir do |dir|
        # setup directory                                                                                                 
        project_id = setup_project(dir)
        project_dir = "#{dir}/projects/#{project_id}"
        `mkdir #{project_dir}/samples`
        `echo 'sample' > #{project_dir}/data.json`

        visit project_path(project_id)

        # check non-table display elements                                                                          
        assert_selector('#directory_browser', visible: true)
        assert_selector('h2.justify-content-center', text: "Project Directory:  \n#{project_id}")
        tframe_selector = 'turbo-frame#project_directory'
        assert_selector(tframe_selector, visible: true)
        assert_selector("#{tframe_selector} strong", text: "#{project_dir}")

        rows = all("#{tframe_selector} tbody tr")
        assert_equal 6, rows.length

        # directories only show directory frame link
        dir_link = rows[2].find('a')
        check_link(dir_link, 'samples', directory_frame_path(path: "#{project_dir}/samples"))

        # files do not show any links
        file_row = rows[3]
        assert_equal 'data.json', file_row.all('td')[1].text
        assert_equal 0, file_row.all('a').length
      end
    end
  end
  
  test 'creating and showing launchers' do
    Dir.mktmpdir do |dir|
      CurrentUser.stubs(:home).returns(Pathname.new(dir).parent.to_s)
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)

      expected_yml = <<~HEREDOC
        ---
        title: the launcher title
        created_at: #{@expected_now}
        form:
        - auto_batch_clusters
        - auto_scripts
        attributes:
          auto_batch_clusters:
            options:
            - - oakley
              - oakley
              - data-max-auto-cores: 80
            - - owens
              - owens
              - data-max-auto-cores: 48
            label: Cluster
            help: ''
            required: false
          auto_scripts:
            options:
            - - my_cool_script.sh
              - "#{dir}/projects/#{project_id}/my_cool_script.sh"
            - - my_cooler_script.bash
              - "#{dir}/projects/#{project_id}/my_cooler_script.bash"
            directory: "#{dir}/projects/#{project_id}"
            label: Script
            help: ''
            required: false
      HEREDOC

      success_message = I18n.t('dashboard.jobs_launchers_created')
      assert_selector('.alert-success', text: "#{success_message}")
      launcher_dir = File.join(dir, 'projects', project_id, '.ondemand', 'launchers', launcher_id)
      assert_equal(expected_yml, File.read("#{launcher_dir}/form.yml"))

      Pathname.new(launcher_dir).children do |child|
        msg = "#{child} is not writable"
        assert child.writable?, msg
      end
      
      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)
    end
  end

  test 'launcher files in shared projects have proper permissions' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      launcher_dir = File.join(dir, 'projects', project_id, '.ondemand', 'launchers', launcher_id)
      assert_equal 0o040770, File.stat(launcher_dir).mode
      assert_equal ['form.yml'], Dir.children(launcher_dir)
      assert_equal 0o0100644, File.stat(File.join(launcher_dir, 'form.yml')).mode
    end
  end
    
  test 'creates new launcher with default items' do
    Dir.mktmpdir do |dir|
      Configuration.stubs(:launcher_default_items).returns(['bc_num_hours'])
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)

      # NOTE: that bc_num_hours is in this YAML.
      expected_yml = <<~HEREDOC
        ---
        title: the launcher title
        created_at: #{@expected_now}
        form:
        - auto_batch_clusters
        - auto_scripts
        - bc_num_hours
        attributes:
          auto_batch_clusters:
            options:
            - - oakley
              - oakley
              - data-max-auto-cores: 80
            - - owens
              - owens
              - data-max-auto-cores: 48
            label: Cluster
            help: ''
            required: false
          auto_scripts:
            options:
            - - my_cool_script.sh
              - "#{dir}/projects/#{project_id}/my_cool_script.sh"
            - - my_cooler_script.bash
              - "#{dir}/projects/#{project_id}/my_cooler_script.bash"
            directory: "#{dir}/projects/#{project_id}"
            label: Script
            help: ''
            required: false
          bc_num_hours:
            min: 1
            step: 1
            label: Number of hours
            help: ''
            required: true
      HEREDOC

      success_message = I18n.t('dashboard.jobs_launchers_created')
      assert_selector('.alert-success', text: "#{success_message}")
      assert_equal(expected_yml, File.read("#{dir}/projects/#{project_id}/.ondemand/launchers/#{launcher_id}/form.yml"))
    end
  end

  test 'showing launchers with auto attributes' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      add_account(project_id, launcher_id)

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)

      expected_accounts = ['pas1604', 'pas1754', 'pas1871', 'pas2051', 'pde0006', 'pzs0714', 'pzs0715', 'pzs1010',
                           'pzs1117', 'pzs1118', 'pzs1124', 'p_s1.71', 'p-s1.71', 'p.s1.71', 'foo-bar', 'p_s1345'].to_set

      assert_equal(expected_accounts, page.all('#launcher_auto_accounts option').map(&:value).to_set)
      assert_equal(["#{project_dir}/my_cool_script.sh", "#{project_dir}/my_cooler_script.bash"].to_set,
                   page.all('#launcher_auto_scripts option').map(&:value).to_set)

      # clusters are automatically added
      assert_equal(['owens', 'oakley'].to_set, page.all('#launcher_auto_batch_clusters option').map(&:value).to_set)
    end
  end

  test 'showing launchers with auto_queues' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      add_account(project_id, launcher_id)
      add_queues(project_id, launcher_id)

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)

      assert_equal 'oakley', find('#launcher_auto_batch_clusters').value
      assert_equal 'pzs1124', find('#launcher_auto_accounts').value
      assert_equal 'batch', find('#launcher_auto_queues').value

      # oakley-only queues are available on the default cluster
      assert_equal '', launcher_option_style('auto_queues', 'serial-40core')
      assert_equal '', launcher_option_style('auto_queues', 'serial-48core')

      # systems is blocked for every account, so it never appears
      assert_selector('#launcher_auto_queues option[value="systems"]', count: 0)

      # switch cluster
      select('owens', from: 'launcher_auto_batch_clusters')
      assert_equal 'batch', find('#launcher_auto_queues').value
      assert_equal 'display: none;', launcher_option_style('auto_queues', 'serial-40core')
      assert_equal 'display: none;', launcher_option_style('auto_queues', 'serial-48core')

      # account-aware
      select('oakley', from: 'launcher_auto_batch_clusters')
      assert_equal('display: none;', launcher_option_style('auto_queues', 'condo-osumed-cpu-40core'))
      assert_equal('', launcher_option_style('auto_queues', 'condo-osumed-cpu-40core-backfill-serial'))

      select('pas2051', from: 'launcher_auto_accounts')
      assert_equal('', launcher_option_style('auto_queues', 'condo-osumed-cpu-40core'))
      assert_equal('display: none;', launcher_option_style('auto_queues', 'condo-osumed-cpu-40core-backfill-serial'))
    end
  end

  test 'submitting a launcher with auto_queues' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')
      add_account(project_id, launcher_id)
      add_queues(project_id, launcher_id)

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click

      select('owens', from: 'launcher_auto_batch_clusters')
      select('pas1871', from: 'launcher_auto_accounts')
      find('#launcher_auto_queues').find("option[value='gpubackfill-parallel']").select_option
      select('my_cooler_script.bash', from: 'launcher_auto_scripts')

      Open3
        .stubs(:capture3)
        .with({}, 'sbatch', '-D', project_dir, '-p', 'gpubackfill-parallel', '-A', 'pas1871',
              '--export', 'NONE', '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['job-id-123', '', exit_success])

      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      find("input[value='#{I18n.t('dashboard.batch_connect_form_launch')}']").click
      assert_selector('.alert-success', text: 'job-id-123')

      cache = JSON.parse(File.read("#{ondemand_dir}/launchers/#{launcher_id}/#{CurrentUser.name}-cache.json"))
      assert_equal('gpubackfill-parallel', cache['auto_queues'])
      assert_equal('pas1871', cache['auto_accounts'])
      assert_equal('owens', cache['auto_batch_clusters'])
    end
  end

  test 'deleting a launcher that succeeds' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')
      launcher_dir = File.join(ondemand_dir, 'launchers', launcher_id)

      # ASSERT SCRIPT DIRECTORY IS CREATED
      assert_equal true, File.directory?(launcher_dir)

      expected_script_files = ["#{launcher_dir}/form.yml", "#{ondemand_dir}/job_log.yml"]
      # ASSERT EXPECTED SCRIPT FILES
      expected_script_files.each do |file_path|
        assert_equal true, File.exist?(file_path), "#{file_path} does not exist"
      end

      accept_confirm do
        find("#delete_#{launcher_id}").click
      end

      assert_selector '.alert-success', text: 'Launcher successfully deleted!'
      # ASSERT SCRIPT DIRECTORY IS DELETED
      assert_not File.directory? launcher_dir
    end
  end

  test 'submitting a script with auto attributes that succeeds' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')
      add_account(project_id, launcher_id)

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)

      # assert defaults
      assert_equal 'oakley', find('#launcher_auto_batch_clusters').value
      assert_equal 'pzs1124', find('#launcher_auto_accounts').value
      assert_equal "#{project_dir}/my_cool_script.sh", find('#launcher_auto_scripts').value
      assert_nil YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"))

      select('owens', from: 'launcher_auto_batch_clusters')
      select('pas2051', from: 'launcher_auto_accounts')
      select('my_cooler_script.bash', from: 'launcher_auto_scripts')

      Open3
        .stubs(:capture3)
        .with({}, 'sbatch', '-D', project_dir, '-A', 'pas2051', '--export', 'NONE', '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['job-id-123', '', exit_success])

      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      click_on 'Launch'
      assert_selector('.alert-success', text: 'job-id-123')
      jobs = YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"), permitted_classes: [Time])
      cache = JSON.parse(File.read("#{ondemand_dir}/launchers/#{launcher_id}/#{CurrentUser.name}-cache.json"))
      
      assert_equal(1, jobs.size)
      assert_equal('job-id-123', jobs[0]['id'])

      assert_equal('owens', cache['auto_batch_clusters'])
      assert_equal('pas2051', cache['auto_accounts'])
      assert_equal("#{project_dir}/my_cooler_script.bash", cache['auto_scripts'])

      # next form visit prefills cached values

      click_on 'Show'
      
      assert_equal 'owens', find('#launcher_auto_batch_clusters').value
      assert_equal 'pas2051', find('#launcher_auto_accounts').value
      assert_equal "#{project_dir}/my_cooler_script.bash", find('#launcher_auto_scripts').value
    end
  end

  # super similar to test above, only it adds auto_job_name
  test 'submitting a script with job name' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')
      add_account(project_id, launcher_id, save: false)

      click_on('Add new option')
      select('Job Name', from: 'add_new_field_select')
      click_on(I18n.t('dashboard.add'))
      fill_in('launcher_auto_job_name', with: 'my cool job name')
      click_on(I18n.t('dashboard.save'))

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)

      # assert defaults
      assert_equal 'oakley', find('#launcher_auto_batch_clusters').value
      assert_equal 'pzs1124', find('#launcher_auto_accounts').value
      assert_equal "#{project_dir}/my_cool_script.sh", find('#launcher_auto_scripts').value
      assert_nil YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"))

      select('owens', from: 'launcher_auto_batch_clusters')
      select('pas2051', from: 'launcher_auto_accounts')
      select('my_cooler_script.bash', from: 'launcher_auto_scripts')

      Open3
        .stubs(:capture3)
        .with({}, 'sbatch', '-D', project_dir,
              '-J', 'project-manager/my cool job name', '-A', 'pas2051', '--export',
              'NONE', '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['job-id-123', '', exit_success])

      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      click_on 'Launch'
      assert_selector('.alert-success', text: 'job-id-123')
      jobs = YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"), permitted_classes: [Time])

      assert_equal(1, jobs.size)
      assert_equal('job-id-123', jobs[0]['id'])
    end
  end

  test 'submitting a script with auto attributes that fails' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')
      add_account(project_id, launcher_id)

      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click
      assert_selector('h1', text: 'the launcher title', count: 1)

      # assert defaults
      assert_equal 'oakley', find('#launcher_auto_batch_clusters').value
      assert_equal 'pzs1124', find('#launcher_auto_accounts').value
      assert_equal "#{project_dir}/my_cool_script.sh", find('#launcher_auto_scripts').value
      assert_nil YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"))

      select('owens', from: 'launcher_auto_batch_clusters')
      select('pas2051', from: 'launcher_auto_accounts')
      select('my_cooler_script.bash', from: 'launcher_auto_scripts')

      Open3
        .stubs(:capture3)
        .with({}, 'sbatch', '-D', project_dir, '-A', 'pas2051', '--export', 'NONE', '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['', 'some error message', exit_failure])

      click_on 'Launch'
      assert_current_path(project_path(project_id))
      assert_selector('.alert-danger', text: "some error message")
      assert_nil YAML.safe_load(File.read("#{ondemand_dir}/job_log.yml"))
    end
  end

  def launcher_cache_test_setup(project_id, launcher_id)
    add_account(project_id, launcher_id)
    add_queues(project_id, launcher_id)
    add_bc_num_hours(project_id, launcher_id)

    find("#edit_#{launcher_id}").click

    click_on 'Add new option'
    select('Job Name', from:'add_new_field_select')
    click_on I18n.t('dashboard.add')
    fill_in('launcher_auto_job_name', with: 'my default job name')

    click_on 'Add new option'
    select('Log Location', from:'add_new_field_select')
    click_on I18n.t('dashboard.add')
    fill_in('launcher_auto_log_location', with: '/my_default_logfile.out')

    click_on 'Add new option'
    select('Cores', from:'add_new_field_select')
    click_on I18n.t('dashboard.add')
    fill_in('launcher_auto_cores', with: '2')

    click_on 'Add new option'
    select('Nodes', from:'add_new_field_select')
    click_on I18n.t('dashboard.add')
    fill_in('launcher_auto_num_nodes', with: '3')

    # add auto_environment_variable
    add_auto_environment_variable(project_id, launcher_id)
    find('#edit_launcher_auto_environment_variable').click
    find("[data-auto-environment-variable='name']").fill_in(with: 'SOME_VARIABLE')
    find('#launcher_auto_environment_variable_SOME_VARIABLE').fill_in(with: 'default_value')
    find('#edit_launcher_auto_environment_variable').click
    click_on(I18n.t('dashboard.save'))
  end

  test 'launchers quick-launch with default values when no cache' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')

      launcher_cache_test_setup(project_id, launcher_id)

      Open3
        .stubs(:capture3)
        .with({"SOME_VARIABLE" => "default_value"}, 
              'sbatch', '-D', project_dir, 
              '-J', 'project-manager/my default job name',
              '-o', '/my_default_logfile.out',
              '-p', 'batch',
              '-A', 'pzs1124', 
              '-t', '01:00:00',
              '-n', '2',
              '--export', 'SOME_VARIABLE', 
              '-N', '3',
              '--parsable', '-M', 'oakley',
              stdin_data: "some_other_command\n")
        .returns(['job-id-123', '', exit_success])
      OodCore::Job::Adapters::Slurm.any_instance
        .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      cache_file = "#{ondemand_dir}/launchers/#{launcher_id}/#{CurrentUser.name}-cache.json"
      refute File.exist?(cache_file)

      click_on 'Launch'
      assert_selector('.alert-success', text: 'job-id-123')

      cache = JSON.parse(File.read(cache_file))
      
      assert_equal('oakley', cache['auto_batch_clusters'])
      assert_equal('pzs1124', cache['auto_accounts'])
      assert_equal('batch', cache['auto_queues'])
      assert_equal("#{project_dir}/my_cool_script.sh", cache['auto_scripts'])
      assert_equal('my default job name', cache['auto_job_name'])
      assert_equal('/my_default_logfile.out', cache['auto_log_location'])
      assert_equal('1', cache['bc_num_hours'])
      assert_equal('2', cache['auto_cores'])
      assert_equal('3', cache['auto_num_nodes'])
      assert_equal('default_value', cache['auto_environment_variable_SOME_VARIABLE'])
    end
  end

  test 'launchers overwrite cache when non-default values are chosen' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')

      launcher_cache_test_setup(project_id, launcher_id)

      cache_file = "#{ondemand_dir}/launchers/#{launcher_id}/#{CurrentUser.name}-cache.json"

      # We simulate the cached values observed in the last test
      cached_values = {
        'auto_batch_clusters'                     => 'oakley',
        'auto_accounts'                           => 'pzs1124',
        'auto_queues'                             => 'batch',
        'auto_scripts'                            => "#{project_dir}/my_cool_script.sh",
        'auto_job_name'                           => 'my default job name',
        'auto_log_location'                       => '/my_default_logfile.out',
        'bc_num_hours'                            => '1',
        'auto_cores'                              => '2',
        'auto_num_nodes'                          => '3',
        'auto_environment_variable_SOME_VARIABLE' => 'default_value'
      }

      File.open(cache_file, 'w') do |f|
        f.write(cached_values.to_json)
      end

      Open3
        .stubs(:capture3)
        .with({"SOME_VARIABLE" => "chosen_value"}, 
              'sbatch', '-D', project_dir, 
              '-J', 'project-manager/my chosen job name',
              '-o', '/my_chosen_logfile.out',
              '-p', 'gpubackfill-parallel',
              '-A', 'pas1871', 
              '-t', '04:00:00',
              '-n', '5',
              '--export', 'SOME_VARIABLE', 
              '-N', '6',
              '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['job-id-123', '', exit_success])
      OodCore::Job::Adapters::Slurm.any_instance
        .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      find("#show_#{launcher_id}").click

      select('owens', from: 'launcher_auto_batch_clusters')
      select('pas1871', from: 'launcher_auto_accounts')
      # Prefer value lookup: shared queue names like "parallel" appear once per cluster.
      find('#launcher_auto_queues').find("option[value='gpubackfill-parallel']").select_option
      select('my_cooler_script.bash', from: 'launcher_auto_scripts')
      fill_in('launcher_auto_job_name', with: '')
      fill_in('launcher_auto_job_name', with: 'my chosen job name')
      fill_in('launcher_auto_log_location', with:'')
      fill_in('launcher_auto_log_location', with:'/my_chosen_logfile.out')
      fill_in('launcher_bc_num_hours', with: '4')
      fill_in('launcher_auto_cores', with: '5')
      fill_in('launcher_auto_num_nodes', with: '6')
      fill_in('launcher_auto_environment_variable_SOME_VARIABLE', with: 'chosen_value')
      
      click_on I18n.t('dashboard.batch_connect_form_launch')
      assert_selector('.alert-success', text: 'job-id-123')

      cache = JSON.parse(File.read(cache_file))
      
      assert_equal('owens', cache['auto_batch_clusters'])
      assert_equal('pas1871', cache['auto_accounts'])
      assert_equal('gpubackfill-parallel', cache['auto_queues'])
      assert_equal("#{project_dir}/my_cooler_script.bash", cache['auto_scripts'])
      assert_equal('my chosen job name', cache['auto_job_name'])
      assert_equal('/my_chosen_logfile.out', cache['auto_log_location'])
      assert_equal('4', cache['bc_num_hours'])
      assert_equal('5', cache['auto_cores'])
      assert_equal('6', cache['auto_num_nodes'])
      assert_equal('chosen_value', cache['auto_environment_variable_SOME_VARIABLE'])
    end
  end

  test 'launchers quick-launch with cached values when present' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      project_dir = File.join(dir, 'projects', project_id)
      ondemand_dir = File.join(project_dir, '.ondemand')

      launcher_cache_test_setup(project_id, launcher_id)

      cache_file = "#{ondemand_dir}/launchers/#{launcher_id}/#{CurrentUser.name}-cache.json"

      # We simulate the cached values observed in the last test
      cached_values = {
        'auto_batch_clusters'                     => 'owens',
        'auto_accounts'                           => 'pas1871',
        'auto_queues'                             => 'gpubackfill-parallel',
        'auto_scripts'                            => "#{project_dir}/my_cooler_script.bash",
        'auto_job_name'                           => 'my chosen job name',
        'auto_log_location'                       => '/my_chosen_logfile.out',
        'bc_num_hours'                            => '4',
        'auto_cores'                              => '5',
        'auto_num_nodes'                          => '6',
        'auto_environment_variable_SOME_VARIABLE' => 'chosen_value'
      }

      File.open(cache_file, 'w') do |f|
        f.write(cached_values.to_json)
      end

      # refresh the page so it picks up the cache.
      visit(project_path(project_id))

      Open3
        .stubs(:capture3)
        .with({"SOME_VARIABLE" => "chosen_value"}, 
              'sbatch', '-D', project_dir, 
              '-J', 'project-manager/my chosen job name',
              '-o', '/my_chosen_logfile.out',
              '-p', 'gpubackfill-parallel',
              '-A', 'pas1871', 
              '-t', '04:00:00',
              '-n', '5',
              '--export', 'SOME_VARIABLE', 
              '-N', '6',
              '--parsable', '-M', 'owens',
              stdin_data: "hostname\n")
        .returns(['job-id-123', '', exit_success])
      OodCore::Job::Adapters::Slurm.any_instance
        .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      find("#launch_#{launcher_id}").click
      assert_selector('.alert-success', text: 'job-id-123')
    end
  end

  test 'editing launchers initializes correctly' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)

      visit project_path(project_id)

      edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
      find("[href='#{edit_launcher_path}']").click

      click_on('Add new option')
      new_field_id = 'add_new_field_select'

      actual_new_options = page.all("##{new_field_id} option").map(&:value).to_set
      expected_new_options = [
        'bc_num_hours', 'auto_queues', 'auto_num_nodes', 'auto_cores',
        'auto_accounts', 'auto_job_name', 'auto_environment_variable',
        'auto_log_location'
      ].to_set
      assert_equal expected_new_options, actual_new_options
    end
  end

  test 'adding new fields to launchers' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)

      visit project_path(project_id)

      edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
      find("[href='#{edit_launcher_path}']").click

      # only shows 'cluster' & 'auto_scripts'
      assert_equal 2, page.all('.editable-form-field').size
      assert_not_nil find('#launcher_auto_batch_clusters')
      assert_not_nil find('#launcher_auto_scripts')
      select('oakley', from: 'launcher_auto_batch_clusters')
      assert_raises(Capybara::ElementNotFound) do
        find('#launcher_bc_num_hours')
      end

      # add bc_num_hours
      add_bc_num_hours(project_id, launcher_id)
      launcher_edit_path = edit_project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_edit_path}']").click

      # now shows 'cluster', 'auto_scripts' & the newly added'bc_num_hours'
      assert_equal 3, page.all('.editable-form-field').size
      assert_not_nil find('#launcher_auto_batch_clusters')
      assert_not_nil find('#launcher_auto_scripts')
      assert_not_nil find('#launcher_bc_num_hours')

      # edit default, min & max
      find('#edit_launcher_bc_num_hours').click
      fill_in('launcher_bc_num_hours', with: 42)
      fill_in('launcher_bc_num_hours_min', with: 20)
      fill_in('launcher_bc_num_hours_max', with: 101)
      find('#launcher_bc_num_hours_fixed').click
      find('#edit_launcher_bc_num_hours').click

      # add auto_environment_variable
      add_auto_environment_variable(project_id, launcher_id)
      find('#edit_launcher_auto_environment_variable').click

      find("[data-auto-environment-variable='name']").fill_in(with: 'SOME_VARIABLE')
      find('#launcher_auto_environment_variable_SOME_VARIABLE').fill_in(with: 'some_value')

      find('#edit_launcher_auto_environment_variable').click

      # correctly saves
      click_on(I18n.t('dashboard.save'))
      success_message = I18n.t('dashboard.jobs_launchers_updated')
      assert_selector('.alert-success', text: "#{success_message}")
      assert_current_path project_path(project_id)

      # NOTE: that bc_num_hours has default, min & max
      expected_yml = <<~HEREDOC
        ---
        title: the launcher title
        created_at: #{@expected_now}
        form:
        - auto_scripts
        - auto_batch_clusters
        - bc_num_hours
        - auto_environment_variable_SOME_VARIABLE
        attributes:
          auto_scripts:
            options:
            - - my_cool_script.sh
              - "#{dir}/projects/#{project_id}/my_cool_script.sh"
            - - my_cooler_script.bash
              - "#{dir}/projects/#{project_id}/my_cooler_script.bash"
            value: "#{dir}/projects/#{project_id}/my_cool_script.sh"
            directory: "#{dir}/projects/#{project_id}"
            label: Script
            help: ''
            required: false
          auto_batch_clusters:
            options:
            - - oakley
              - oakley
              - data-max-auto-cores: 80
            - - owens
              - owens
              - data-max-auto-cores: 48
            value: oakley
            label: Cluster
            help: ''
            required: false
          bc_num_hours:
            min: 20
            step: 1
            value: '42'
            fixed: true
            max: 101
            label: Number of hours
            help: ''
            required: true
          auto_environment_variable_SOME_VARIABLE:
            value: some_value
            label: 'Environment Variable: SOME_VARIABLE'
            help: ''
            required: false
      HEREDOC

      assert_equal(expected_yml, File.read("#{dir}/projects/#{project_id}/.ondemand/launchers/#{launcher_id}/form.yml"))
    end
  end

  test 'removing launcher fields' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)

      # add bc_num_hours
      add_bc_num_hours(project_id, launcher_id)
      add_account(project_id, launcher_id)

      # go to edit it and see that there is cluster and bc_num_hours
      visit project_path(project_id)
      edit_launcher_path = edit_project_launcher_path(project_id, launcher_id)
      find("[href='#{edit_launcher_path}']").click
      # puts page.body
      assert_equal 4, page.all('.editable-form-field').size
      assert_not_nil find('#launcher_auto_batch_clusters')
      assert_not_nil find('#launcher_auto_scripts')
      assert_not_nil find('#launcher_bc_num_hours')
      assert_not_nil find('#launcher_auto_accounts')
      select('oakley', from: 'launcher_auto_batch_clusters')

      # remove bc num hours and it's not in the form
      find('#remove_launcher_bc_num_hours').click
      assert_equal 3, page.all('.editable-form-field').size
      assert_not_nil find('#launcher_auto_batch_clusters')
      assert_not_nil find('#launcher_auto_scripts')
      assert_not_nil find('#launcher_auto_accounts')
      assert_raises(Capybara::ElementNotFound) do
        find('#launcher_bc_num_hours')
      end

      # correctly saves
      click_on(I18n.t('dashboard.save'))
      success_message = I18n.t('dashboard.jobs_launchers_updated')
      assert_selector('.alert-success', text: "#{success_message}")
      assert_current_path project_path(project_id)

      expected_yml = <<~HEREDOC
        ---
        title: the launcher title
        created_at: #{@expected_now}
        form:
        - auto_accounts
        - auto_scripts
        - auto_batch_clusters
        attributes:
          auto_accounts:
            options:
            - pzs1124
            - pzs1118
            - pzs1117
            - p_s1345
            - pzs1010
            - pzs0715
            - pzs0714
            - pde0006
            - pas2051
            - pas1871
            - p_s1.71
            - p-s1.71
            - p.s1.71
            - pas1754
            - pas1604
            - foo-bar
            value: pzs1124
            label: Account
            help: ''
            required: false
          auto_scripts:
            options:
            - - my_cool_script.sh
              - "#{dir}/projects/#{project_id}/my_cool_script.sh"
            - - my_cooler_script.bash
              - "#{dir}/projects/#{project_id}/my_cooler_script.bash"
            value: "#{dir}/projects/#{project_id}/my_cool_script.sh"
            directory: "#{dir}/projects/#{project_id}"
            label: Script
            help: ''
            required: false
          auto_batch_clusters:
            options:
            - - oakley
              - oakley
              - data-max-auto-cores: 80
            - - owens
              - owens
              - data-max-auto-cores: 48
            value: oakley
            label: Cluster
            help: ''
            required: false
      HEREDOC

      assert_equal(expected_yml, File.read("#{dir}/projects/#{project_id}/.ondemand/launchers/#{launcher_id}/form.yml"))
    end
  end

  test 'cant show invalid project' do
    visit project_path('1')
    assert_current_path('/projects')
    assert_selector('.alert-danger', text: 'Cannot find project 1')
  end

  test 'cant edit invalid project' do
    visit edit_project_path('1')
    assert_current_path('/projects')
    assert_selector('.alert-danger', text: 'Cannot find project 1')
  end

  test 'cant create launcher when project is invalid' do
    visit edit_project_launcher_path('1', '1')
    assert_current_path('/projects')
    assert_selector('.alert-danger', text: "Cannot find project: 1")
  end

  test 'cant show launcher when project is invalid' do
    visit project_launcher_path('1', '1')
    assert_current_path('/projects')
    assert_selector('.alert-danger', text: "Cannot find project: 1")
  end

  test 'cant edit launcher when project is invalid' do
    visit edit_project_launcher_path('1', '1')
    assert_current_path('/projects')
    assert_selector('.alert-danger', text: "Cannot find project: 1")
  end

  test 'cant show invalid launcher' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      visit project_launcher_path(project_id, '12345678')
      assert_current_path("/projects/#{project_id}")
      assert_selector('.alert-danger', text: "Cannot find launcher 12345678")
    end
  end

  test 'cant edit invalid launcher' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      visit edit_project_launcher_path(project_id, '12345678')
      assert_current_path("/projects/#{project_id}")
      assert_selector('.alert-danger', text: "Cannot find launcher 12345678")
    end
  end

  test 'workflows are hidden and disabled when unsupported' do
    Workflow.stubs(:supported?).returns(false)

    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)

      visit project_path(project_id)
      assert_no_text(I18n.t('dashboard.jobs_workflows'))

      visit new_project_workflow_path(project_id)
      assert_current_path(project_path(project_id))
      assert_selector('.alert-danger', text: I18n.t('dashboard.jobs_workflows_not_supported'))
    end
  end

  # this test:
  # creates a project & launcher with auto_accounts
  # excludes some of the accounts from auto_accounts in launcher#edit
  # asserts that they've actually been removed from launcher#show
  # adds some of the accounts back in launcher#edit
  # asserts that the _new_ list of excluded accounts have actually been removed from launcher#show
  test 'excluding and including select options' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      add_account(project_id, launcher_id)

      sleep 0.5
      visit edit_project_launcher_path(project_id, launcher_id)

      find('#edit_launcher_auto_accounts').click

      # There are 7 allowed accounts before the 4 excluded ones
      counter = 8
      exclude_accounts = ['pas2051', 'pas1871', 'p_s1.71', 'p-s1.71']
      exclude_accounts.each do |_acct|
        counter += 1
        html_acct = "option#{counter}"
        rm_btn = find("#launcher_auto_accounts_remove_#{html_acct}")
        add_btn = find("#launcher_auto_accounts_add_#{html_acct}")

        # rm is enabled and add is disabled.
        assert_equal('false', rm_btn[:disabled])
        assert_equal('true', add_btn[:disabled])
        rm_btn.click

        # after clicking, they toggle
        assert_equal('true', rm_btn[:disabled])
        assert_equal('false', add_btn[:disabled])
      end

      find('#save_launcher_edit').click
      assert_current_path(project_path(project_id))
      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click

      # now let's check launchers#show to see if they've actually been excluded.
      show_account_options = page.all('#launcher_auto_accounts option').map(&:value)
      exclude_accounts.each do |acct|
        refute(show_account_options.include?(acct), "#{acct} is shown as an option")
      end

      visit edit_project_launcher_path(project_id, launcher_id)
      find('#edit_launcher_auto_accounts').click

      counter = 8
      exclude_accounts.each do |acct|
        counter += 1
        html_acct = "option#{counter}"
        rm_btn = find("#launcher_auto_accounts_remove_#{html_acct}")
        add_btn = find("#launcher_auto_accounts_add_#{html_acct}")

        # now add is enabled and rm is disabled. (opposite of the above)
        assert_equal('false', add_btn[:disabled])
        assert_equal('true', rm_btn[:disabled])
        add_btn.click

        # after clicking, they toggle
        assert_equal('true', add_btn[:disabled])
        assert_equal('false', rm_btn[:disabled])
      end

      find('#save_launcher_edit').click
      assert_current_path(project_path(project_id))
      launcher_path = project_launcher_path(project_id, launcher_id)
      find("[href='#{launcher_path}'].btn-info").click

      # now let's check launchers#show and they should be back.
      show_account_options = page.all('#launcher_auto_accounts option').map(&:value)
      exclude_accounts.each do |acct|
        assert(show_account_options.include?(acct))
      end
    end
  end

  test 'fixing select options' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      add_account(project_id, launcher_id)

      sleep 0.5
      visit edit_project_launcher_path(project_id, launcher_id)

      find('#edit_launcher_auto_accounts').click
      accounts_select = find('#launcher_auto_accounts')
      account_options = accounts_select.all('option')
      find('#launcher_auto_accounts_fixed').click

      # Validate that UI changes when field is fixed.
      assert_equal('true', accounts_select[:disabled])
      counter = 0 # mimic id logic
      account_options.each do |option|
        counter += 1
        html_option = "option#{counter}"
        rm_btn = find("#launcher_auto_accounts_remove_#{html_option}")
        add_btn = find("#launcher_auto_accounts_add_#{html_option}")

        option_text_strike = option.selected? ? 0 : 1
        assert_selector("li.text-strike > button#launcher_auto_accounts_add_#{html_option}", count: option_text_strike)
        assert_equal(true, option.disabled?)
        assert_equal('true', add_btn[:disabled])
        assert_equal('true', rm_btn[:disabled])
      end
    end
  end

  # this test is similar to the one above, only it captures
  # the case when you've added the field, but haven't saved
  # it yet. See https://github.com/OSC/ondemand/issues/3017
  test 'excluding newly created options' do
    Dir.mktmpdir do |dir|
      project_id = setup_project(dir)
      launcher_id = setup_launcher(project_id)
      visit(edit_project_launcher_path(project_id, launcher_id))

      # now add 'auto_accounts'
      click_on('Add new option')
      select('Account', from: 'add_new_field_select')
      click_on(I18n.t('dashboard.add'))
      find('#edit_launcher_auto_accounts').click

      counter = 0
      ['pas2051', 'pas1871', 'pas1754', 'pas1604'].each do |acct|
        counter += 1
        html_acct = "option#{counter}"
        rm_btn = find("#launcher_auto_accounts_remove_#{html_acct}")
        add_btn = find("#launcher_auto_accounts_add_#{html_acct}")

        # rm is enabled and add is disabled.
        assert_equal('false', rm_btn[:disabled])
        assert_equal('true', add_btn[:disabled])
        rm_btn.click

        # after clicking, they toggle
        assert_equal('true', rm_btn[:disabled])
        assert_equal('false', add_btn[:disabled])
      end
    end
  end

  test 'creating project from template updates forms' do
    Dir.mktmpdir do |dir|
      Project.stubs(:dataroot).returns(Pathname.new(dir))
      Configuration.stubs(:project_template_dir).returns("#{Rails.root}/test/fixtures/projects")

      visit(projects_root_path)
      click_on(I18n.t('dashboard.jobs_create_template_project'))

      select('Chemistry 5533', from: 'project_template')

      # nothing in the users' project directory yet.
      assert_equal(['.project_lookup'], Dir.children(dir))
      assert_equal('', File.read("#{dir}/.project_lookup"))

      click_on(I18n.t('dashboard.save'))
      sleep 2

      assert_equal(2, Dir.children(dir).size)
      project_dir = Dir.children(dir).select { |path| File.directory?("#{dir}/#{path}") }.first
      abs_project_dir = "#{dir}/#{project_dir}"

      # 3 shell scripts, 3 forms were copied
      assert_equal(3, Dir.glob("#{abs_project_dir}/*.sh").size)
      forms = Dir.glob("#{abs_project_dir}/.ondemand/**/*/form.yml")
      assert_equal(3, forms.size)

      launcher_id = '8woi7ghd'
      orig_form = "#{Rails.root}/test/fixtures/projects/chemistry-5533/.ondemand/launchers/#{launcher_id}/form.yml"
      orig_form = YAML.safe_load(File.read(orig_form))

      new_form = "#{abs_project_dir}/.ondemand/launchers/#{launcher_id}/form.yml"
      new_form = YAML.safe_load(File.read(new_form))

      # 'form' & 'title' are the same
      assert_equal(orig_form['form'], new_form['form'])
      assert_equal(orig_form['title'], new_form['title'])

      # every auto_scripts option was copied and has the _new_ project location.
      new_auto_scripts = new_form['attributes']['auto_scripts']['options']
      new_auto_scripts.sort_by do |option|
        # ruby 2.7 doesn't sort the same way
        option[0].match('\d').to_s.to_i
      end.each_with_index do |option, idx|
        filename = "assignment_#{idx + 1}.sh"
        full_path = "#{abs_project_dir}/#{filename}"
        assert_equal(filename, option[0])
        assert_equal(full_path, option[1])
      end
    end
  end

  test 'submitting launchers from a template project works' do
    Dir.mktmpdir do |dir|
      # use different accounts than what the template was generated with
      ['oakley', 'owens'].each do |cluster|
        Open3.stubs(:capture3)
             .with({}, 'sacctmgr', '-nP', 'show', 'users', 'withassoc',
                   'format=account,qos', 'where', 'user=me', "cluster=#{cluster}", stdin_data: '')
             .returns([File.read("test/fixtures/cmd_output/sacctmgr_show_accts_#{cluster}_alt.txt"), '', exit_success])
      end

      Project.stubs(:dataroot).returns(Pathname.new(dir))
      Configuration.stubs(:project_template_dir).returns("#{Rails.root}/test/fixtures/projects")

      visit(projects_root_path)
      click_on(I18n.t('dashboard.jobs_create_template_project'))

      select('Chemistry 5533', from: 'project_template')
      click_on(I18n.t('dashboard.save'))

      assert_current_path(projects_root_path)
      ref = find("a[title='#{I18n.t('dashboard.jobs_project_open_label', name: 'Chemistry 5533')}']")
      chem_project_path = ref[:href]
      ref.click

      input_data = File.read('test/fixtures/projects/chemistry-5533/assignment_1.sh')
      project_dir = Dir.children(dir).select { |p| Pathname.new("#{dir}/#{p}").directory? }.first
      project_dir = "#{dir}/#{project_dir}"

      # NOTE: we're using pzs2124 from sacctmgr_show_accts_alt.txt instead of pzs1124
      # from the template.
      Open3
        .stubs(:capture3)
        .with({}, 'sbatch', '-D', project_dir, '-A', 'pzs2124', '--export', 'NONE', '--parsable', '-M', 'owens',
              stdin_data: input_data)
        .returns(['job-id-123', '', exit_success])

      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:info).returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))

      assert_current_path(chem_project_path)
      find('#launch_8woi7ghd').click

      assert_selector('.alert-success', text: 'job-id-123')

      # sleep here because this test can error with Errno::ENOTEMPTY: Directory not empty @ dir_s_rmdir
      # something still has a hold on these files.
      sleep 2
    end
  end

  test 'importing a shared project' do
    Dir.mktmpdir do |dir|
      Project.stubs(:dataroot).returns(Pathname.new(dir))

      visit(projects_root_path)
      find("a[title='#{I18n.t('dashboard.jobs_import_shared_project')}']").click

      # Bootstrap adds .show only once the collapse transition has finished.
      within('#load-import-pane.show') do
        fill_in('project_directory', with: "#{Rails.root}/test/fixtures/projects/chemistry-5533")
        find('#import_project').click
      end

      # The flash exists only on the page rendered after the import's redirect.
      assert_selector('.alert-success', text: I18n.t('dashboard.jobs_project_imported'))
      assert_current_path(projects_root_path)
      assert_selector('a[href="/projects/abc123"]', text: 'Chemistry 5533')
    end
  end
end
