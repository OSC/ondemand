# frozen_string_literal: true

# TODO: Refactor batch_connect_test.rb to include tests that require slurm
# (testing that things submit) and pull out/write tests for widgets (do not
# require form submission) into this file - perhaps a batch_connect_test/
# directory

require 'application_system_test_case'
require 'ood_core/job/adapters/slurm'

class BatchConnectWidgetsTest < ApplicationSystemTestCase
  def setup
    stub_sys_apps
    stub_user
    Configuration.stubs(:bc_dynamic_js).returns(true)
    Configuration.stubs(:bc_dynamic_js?).returns(true) #stub the alias too
  end

  def make_bc_app(dir, form)
    SysRouter.stubs(:base_path).returns(Pathname.new(dir))
    app_dir = "#{dir}/app".tap { |d| Dir.mkdir(d) }
    stub_scontrol
    stub_sacctmgr
    stub_git(app_dir)
    Pathname.new(app_dir).join('form.yml').write(form)
  end

  test 'path_selector can be hidden with data-hide-*' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
          - hide_path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}"
          hide_path:
            widget: 'select'
            options:
              - ['show path', 'show path']
              - ['hide path', 'hide path', data-hide-path: true]
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')

      select('show path', from: 'batch_connect_session_context_hide_path')
      assert find('#batch_connect_session_context_path')
      assert find("[data-bs-target='#batch_connect_session_context_path_path_selector']")

      select('hide path', from: 'batch_connect_session_context_hide_path')
      refute find('#batch_connect_session_context_path', visible: :hidden).visible?
      refute find("[data-bs-target='#batch_connect_session_context_path_path_selector']", visible: :hidden).visible?
    end
  end

  test 'path_selector can filter by file type matching an expression' do
    Dir.mktmpdir('path-selector-', Rails.root.join('tmp')) do |dir|
      apps_dir = File.join(dir, 'apps')
      files_dir = File.join(dir, 'files')
      FileUtils.mkdir_p([apps_dir, files_dir])
      ['test.py', 'test.rbpy'].each { |name| FileUtils.touch(File.join(files_dir, name)) }

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{files_dir}"
            show_files: true
            file_pattern: \\.py
      HEREDOC

      make_bc_app(apps_dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      click_on 'Select Path'

      table = '#batch_connect_session_context_path_path_selector_table tbody'
      assert_selector "#{table} td", exact_text: 'test.py'
      assert_no_selector "#{table} td", exact_text: 'test.rbpy'
    end
  end

  test 'path_selector handles invalid regular expressions' do
    Dir.mktmpdir('path-selector-', Rails.root.join('tmp')) do |dir|
      apps_dir = File.join(dir, 'apps')
      files_dir = File.join(dir, 'files')
      FileUtils.mkdir_p([apps_dir, files_dir])
      ['test.py', 'test.rb'].each { |name| FileUtils.touch(File.join(files_dir, name)) }

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{files_dir}"
            show_files: true
            file_pattern: \.doesn't(compile
      HEREDOC

      make_bc_app(apps_dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      assert_selector '.alert-danger', text: 'did not compile'
    end
  end

  test 'path_selector handles no provided file pattern' do
    Dir.mktmpdir('path-selector-', Rails.root.join('tmp')) do |dir|
      apps_dir = File.join(dir, 'apps')
      files_dir = File.join(dir, 'files')
      FileUtils.mkdir_p([apps_dir, files_dir])
      # Plain files avoid Tempfile's GC cleanup before browser assertions finish.
      ['test.py', 'test.rb'].each { |name| FileUtils.touch(File.join(files_dir, name)) }

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{files_dir}"
            show_files: true
      HEREDOC

      make_bc_app(apps_dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      click_on 'Select Path'

      table = '#batch_connect_session_context_path_path_selector_table tbody'
      assert_selector "#{table} tr", count: 2
      assert_selector "#{table} td", exact_text: 'test.py'
      assert_selector "#{table} td", exact_text: 'test.rb'
    end
  end

  test 'path_selector will not have URL encoded data' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")
      base_id = 'batch_connect_session_context_path'
      filename = "#{Rails.root}/tmp/file with spaces"
      FileUtils.touch(filename)

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}/tmp"
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      click_on 'Select Path'
      sleep 0.5

      find('span', text: 'file with spaces').click
      find("##{base_id}_path_selector_button").click

      assert_equal(filename, find("##{base_id}").value)
    end
  end

  test 'path_selector handles filenames with # and +' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")
      base_id = 'batch_connect_session_context_path'
      Dir.mktmpdir do |tmpdir|
        name = '#foo+bar.txt#'
        filename = "#{tmpdir}/#{name}"
        FileUtils.touch(filename)

        form = <<~HEREDOC
          ---
          cluster:
            - owens
          form:
            - path
          attributes:
            path:
              widget: 'path_selector'
              directory: "#{tmpdir}"
        HEREDOC

        Pathname.new("#{dir}/app/").join('form.yml').write(form)

        visit new_batch_connect_session_context_url('sys/app')

        click_on 'Select Path'
        sleep 0.5

        find('span', exact_text: name).click
        find("##{base_id}_path_selector_button").click

        assert_equal(filename, find("##{base_id}").value)
      end
    end
  end

  test 'path_selector retains URL encodes if they are present' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")
      base_id = 'batch_connect_session_context_path'
      filename = "#{Rails.root}/tmp/#{CGI.escape('foo/ bar.txt')}"
      FileUtils.touch(filename)

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}/tmp"
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      click_on 'Select Path'
      sleep 0.5

      # note the text here is URL encoded
      find('span', text: 'foo%2F+bar.txt').click
      find("##{base_id}_path_selector_button").click

      # note that the variable 'filename' is URL encoded
      assert_equal(filename, find("##{base_id}").value)
    end
  end

  test 'data-label-* allows select options to dynamically change the label of another form element' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - node_type
          - cores
        attributes:
          node_type:
            widget: select
            options:
              - ['small', 'small', data-label-cores: 'Number of Cores (1-4)']
              - ['medium', 'medium', data-label-cores: 'Number of Cores (1-8)']
              - ['large', 'large', data-label-cores: 'Number of Cores (1-16)']
          cores:
            widget: "number_field"
            required: true
            value: 1
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')

      label = find("label[for='batch_connect_session_context_cores']")
      assert_equal label.text, "Number of Cores (1-4)"

      select('medium', from: 'batch_connect_session_context_node_type')

      label = find("label[for='batch_connect_session_context_cores']")
      assert_equal label.text, "Number of Cores (1-8)"
    end
  end

  test 'data-label restores default label when option has no directive' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - node_type
          - cores
        attributes:
          node_type:
            widget: select
            options:
              - ['small', 'small', data-label-cores: 'Number of Cores (1-4)']
              - ['medium', 'medium']
              - ['large', 'large', data-label-cores: 'Number of Cores (1-16)']
          cores:
            widget: "number_field"
            label: "Number of Cores"
            required: true
            value: 1
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores (1-4)', label.text

      select('medium', from: bc_ele_id('node_type'))
      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores', label.text

      select('large', from: bc_ele_id('node_type'))
      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores (1-16)', label.text

      select('medium', from: bc_ele_id('node_type'))
      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores', label.text
    end
  end

  test 'data-label keeps default when initially selected option has no directive' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - node_type
          - cores
        attributes:
          node_type:
            widget: select
            options:
              - ['small', 'small']
              - ['medium', 'medium', data-label-cores: 'Number of Cores (1-8)']
              - ['large', 'large', data-label-cores: 'Number of Cores (1-16)']
          cores:
            widget: "number_field"
            label: "Number of Cores"
            required: true
            value: 1
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores', label.text
      refute_equal 'undefined', label.text

      select('medium', from: bc_ele_id('node_type'))
      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores (1-8)', label.text

      select('small', from: bc_ele_id('node_type'))
      label = find("label[for='#{bc_ele_id('cores')}']")
      assert_equal 'Number of Cores', label.text
    end
  end
  
  test 'global_bc_form_items work correctly' do
    Dir.mktmpdir do |dir|
      app_dir = "#{dir}/app".tap { |d| FileUtils.mkdir(d) }
      Configuration.stubs(:config).returns({ 
        global_bc_form_items: {
          global_queues: {
            widget: 'select',
            label: 'Special Queues',
            options: [
              ['A', 'a'],
              ['B', 'b'],
              ['C', 'c']
            ]
          }
        }
      })

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_queues
      HEREDOC

      make_bc_app(app_dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget = find("##{bc_ele_id('global_queues')}")
      options = find_all_options('global_queues', nil)
      label = find("[for='#{bc_ele_id('global_queues')}']")

      assert_equal('select', widget.tag_name)
      assert_equal(['a', 'b', 'c'], options.map(&:value))
      assert_equal(['A', 'B', 'C'], options.map(&:text))

      assert_equal('Special Queues', label.text)
    end
  end

  test 'global_bc_form_items default correctly' do
    Dir.mktmpdir do |dir|
      app_dir = "#{dir}/app".tap { |d| FileUtils.mkdir(d) }

      # no configuration for 'global_queues'
      Configuration.stubs(:config).returns({})

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_queues
      HEREDOC

      make_bc_app(app_dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget = find("##{bc_ele_id('global_queues')}")
      label = find("[for='#{bc_ele_id('global_queues')}']")

      # not a select widget, it's a text input with the default label
      assert_equal('input', widget.tag_name)
      assert_equal('text', widget[:type])
      assert_equal('Global Queues', label.text)
    end
  end

  test 'forms correctly deal with capitalized ids' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        form:
          - switcher
          - Eastern_City
          - Western_City
        attributes:
          switcher:
            widget: 'select'
            options:
              - ["east", data-hide-Western-City: true]
              - ["west", data-hide-Eastern-City: true]
      HEREDOC

      make_bc_app(dir, form)

      visit(new_batch_connect_session_context_url('sys/app'))

      # select east, and west is no longer visible. Also note that the id is lowercase.
      select('east', from: bc_ele_id('switcher'))
      assert(find("##{bc_ele_id('eastern_city')}").visible?)
      refute(find("##{bc_ele_id('western_city')}", visible: false).visible?)

      # select west, and now ease is no longer visible
      select('west', from: bc_ele_id('switcher'))
      assert(find("##{bc_ele_id('western_city')}").visible?)
      refute(find("##{bc_ele_id('eastern_city')}", visible: false).visible?)
    end
  end

  test 'weird ids like aa_b_cc work' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        form:
        - aa
        - aa_b_cc
        attributes:
          aa:
            widget: select
            options:
              - [ "foo", "foo",	data-hide-aa-b-cc: true]
              - ['bar', 'bar']
          aa_b_cc:
            widget: text_field
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # foo is default, so aa_b_cc should be hidden
      assert('foo', find("##{bc_ele_id('aa')}").value)
      refute(find("##{bc_ele_id('aa_b_cc')}", visible: false).visible?)

      # select bar, and now aa_b_cc is available.
      select('bar', from: bc_ele_id('aa'))
      assert(find("##{bc_ele_id('aa_b_cc')}").visible?)
    end
  end

  test 'radio_buttons accept scalar and array options' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - scalar
          - vector
        attributes:
          scalar:
            widget: radio_button
            options:
              - one
              - two
          vector:
            widget: radio_button
            options:
              - [Three, three]
              - [Four, four]
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # values are all lowercase
      assert_equal('one', find("##{bc_ele_id('scalar_one')}").value)
      assert_equal('two', find("##{bc_ele_id('scalar_two')}").value)
      assert_equal('three', find("##{bc_ele_id('vector_three')}").value)
      assert_equal('four', find("##{bc_ele_id('vector_four')}").value)

      # one and two's labels are lowercase, but Three and Four have uppercase labels.
      assert_equal('one', find("[for='#{bc_ele_id('scalar_one')}']").text)
      assert_equal('two', find("[for='#{bc_ele_id('scalar_two')}']").text)
      assert_equal('Three', find("[for='#{bc_ele_id('vector_three')}']").text)
      assert_equal('Four', find("[for='#{bc_ele_id('vector_four')}']").text)
    end
  end

  test 'radio_buttons accept html options among other attributes' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - test_radio
        attributes:
          test_radio:
            widget: radio_button
            options:
              - one
              - two
            html_options:
              class: 'text-danger'
              data:
                special: 'yes'
            help: 'my cool help'
            label: 'my even cooler label'
            required: true
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('test_radio')}_wrapper > div > small")
      group_wrapper = find("##{bc_ele_id('test_radio')}_wrapper > div")
      label = find("##{bc_ele_id('test_radio')}_label")

      # html_options overrides default class mb-3
      assert_equal('text-danger', group_wrapper['class'])
      assert_text(help, 'my cool help')
      assert_text(label, 'my even cooler label')
      ['one', 'two'].each do |option|
        ele = find("##{bc_ele_id('test_radio')}_#{option}")
        assert(ele['required'])
        assert_equal('yes', ele['data-special'])
      end
    end
  end

  test 'auto modules are case sensitive' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_MODULE_FILE_DIR: 'test/fixtures/modules' }) do
        form = <<~HEREDOC
          cluster: owens
          form:
          - auto_modules_R
          - module_hider
          attributes:
            module_hider:
              widget: select
              options:
                - ['show', 'show']
                - ['hide', 'hide',	data-hide-auto-modules-r: true]
        HEREDOC

        make_bc_app(dir, form)
        visit new_batch_connect_session_context_url('sys/app')

        # just to be sure auto_modules_r actually populates with module options
        assert_equal(20, find_all_options('auto_modules_r', nil).size)
        assert(find("##{bc_ele_id('auto_modules_r')}").visible?)

        # select hide and auto_modules_r isn't visible anymore.
        select('hide', from: bc_ele_id('module_hider'))
        refute(find("##{bc_ele_id('auto_modules_r')}", visible: :hidden).visible?)

        # select show and it's back.
        select('show', from: bc_ele_id('module_hider'))
        assert(find("##{bc_ele_id('auto_modules_r')}").visible?)
      end
    end
  end

  test 'auto modules handle nested modules' do
    Dir.mktmpdir do |dir|
      with_modified_env({ OOD_MODULE_FILE_DIR: 'test/fixtures/modules' }) do
        form = <<~HEREDOC
          cluster: ascend
          form:
            - auto_modules_nest-test/regular
            - auto_modules_nest-test/super
        HEREDOC

        stub_ascend
        make_bc_app(dir, form)
        visit new_batch_connect_session_context_url('sys/app')

        # super and regular variants have all the right versions
        super_opts = find_all_options('auto_modules_nest_test_super', nil).map(&:text).to_set
        assert_equal(['default', '1.0', '2.0', '3.0'].to_set, super_opts)

        regular_opts = find_all_options('auto_modules_nest_test_regular', nil).map(&:text).to_set
        assert_equal(['default', '1.0', '1.2', '1.3'].to_set, regular_opts)
      end
    end
  end

  test 'data-options-for-' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        form:
          - cluster
          - node_type
        attributes:
          cluster:
            widget: "select"
            options:
              - owens
              - pitzer
          node_type:
            widget: "select"
            options:
              - standard
              - ['gpu', 'gpu', data-option-for-cluster-pitzer: false]
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')

      # owens is selected, standard and gpu are both visible
      select('owens', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")

      assert_equal "standard", options[0]["innerHTML"]
      assert_equal '', find_option_style('node_type', 'gpu')

      # select gpu, to test that it's deselected properly when pitzer is selected
      select('gpu', from: 'batch_connect_session_context_node_type')

      # pitzer is selected, gpu is not visible
      select('pitzer', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")
      
      assert_equal "standard", options[0]["innerHTML"]
      assert_equal 'display: none;', find_option_style('node_type', 'gpu')

      # value of node_type has gone back to standard
      assert_equal 'standard', find('#batch_connect_session_context_node_type').value
    end
  end

  test 'data-option-exlusive-for-' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        form:
          - cluster
          - node_type
        attributes:
          cluster:
            widget: "select"
            options:
              - owens
              - pitzer
          node_type:
            widget: "select"
            options:
              - standard
              - ['gpu', 'gpu', data-exclusive-option-for-cluster-owens: true]
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')

      # owens is selected, standard and gpu are both visible
      select('owens', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")

      assert_equal "standard", options[0]["innerHTML"]
      assert_equal '', find_option_style('node_type', 'gpu')

      # select gpu, to test that it's deselected properly when pitzer is selected
      select('gpu', from: 'batch_connect_session_context_node_type')

      # pitzer is selected, gpu is not visible
      select('pitzer', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")

      assert_equal "standard", options[0]["innerHTML"]
      assert_equal 'display: none;', find_option_style('node_type', 'gpu')

      # value of node_type has gone back to standard
      assert_equal 'standard', find('#batch_connect_session_context_node_type').value
    end
  end

  test 'data-option-for-cluster with dashed cluster names' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        form:
          - cluster
          - node_type
        attributes:
          cluster:
            widget: "select"
            options:
              - owens
              - ['Next Gen Ascend', 'next-gen_ascend']
          node_type:
            widget: "select"
            options:
              - standard
              - ['gpu', 'gpu', data-option-for-cluster-next-gen-ascend: false]
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # owens is selected, standard and gpu are both visible
      select('owens', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")

      assert_equal "standard", options[0]["innerHTML"]
      assert_equal '', find_option_style('node_type', 'gpu')

      # select gpu, to test that it's deselected properly when nextgen-ascend is selected
      select('gpu', from: 'batch_connect_session_context_node_type')

      # Next Gen Ascend is selected, gpu is not visible
      select('Next Gen Ascend', from: 'batch_connect_session_context_cluster')
      options = find_all("#batch_connect_session_context_node_type option")

      assert_equal "standard", options[0]["innerHTML"]
      assert_equal 'display: none;', find_option_style('node_type', 'gpu')

      # value of node_type has gone back to standard
      assert_equal 'standard', find('#batch_connect_session_context_node_type').value
    end
  end

  test 'data-option-for-cluster with underscore cluster id uses hyphenated attribute name' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        form:
          - cluster
          - node_type
        attributes:
          cluster:
            widget: "select"
            options:
              - owens
              - ['Ascend Nextgen', 'ascend_nextgen']
          node_type:
            widget: "select"
            options:
              - standard
              - ['gpu', 'gpu', data-option-for-cluster-ascend-nextgen: false]
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      select('owens', from: 'batch_connect_session_context_cluster')
      assert_equal '', find_option_style('node_type', 'gpu')

      select('gpu', from: 'batch_connect_session_context_node_type')

      select('Ascend Nextgen', from: 'batch_connect_session_context_cluster')
      assert_equal 'display: none;', find_option_style('node_type', 'gpu')
      assert_equal 'standard', find('#batch_connect_session_context_node_type').value
    end
  end

  test 'data-option-for- keeps the value when a duplicate option with a different label is shown' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - node_type
        - python_version
      attributes:
        node_type:
          widget: select
          options:
            - cpu
            - gpu
        python_version:
          widget: select
          options:
            - ['3.10', '3.10']
            - ['3.12 (CPU build)', '3.12', data-option-for-node-type-gpu: false]
            - ['3.12 (GPU build)', '3.12', data-option-for-node-type-cpu: false]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      select('3.12 (CPU build)', from: bc_ele_id('python_version'))
      assert_equal('3.12', find_value('python_version'))

      # the CPU build is hidden, so its visible duplicate is selected
      # instead of falling back to the first option.
      select('gpu', from: bc_ele_id('node_type'))
      assert_equal('3.12', find_value('python_version'))
      assert_equal('3.12 (GPU build)', find("##{bc_ele_id('python_version')} option:checked").text)
    end
  end

  test 'data-option-for- selects a duplicate label when no duplicate value is shown' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - node_type
        - python_version
      attributes:
        node_type:
          widget: select
          options:
            - cpu
            - gpu
        python_version:
          widget: select
          options:
            - ['3.10', '3.10']
            - ['Latest', '3.12', data-option-for-node-type-gpu: false]
            - ['Latest', '3.11', data-option-for-node-type-cpu: false]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      find("##{bc_ele_id('python_version')} option[value='3.12']").select_option
      assert_equal('3.12', find_value('python_version'))

      # no visible option has the value 3.12, so the visible option with
      # the same label is selected instead of falling back to the first option.
      select('gpu', from: bc_ele_id('node_type'))
      assert_equal('3.11', find_value('python_version'))
    end
  end

  test 'data-option-for- selects the first visible option when the hidden selection stays hidden' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - python_module
        - python_version
      attributes:
        python_module:
          widget: select
          options:
            - ['python', 'python']
            - ['Legacy python', 'legacy']
            - ['Custom module', 'custom']
        python_version:
          widget: select
          options:
            - ['3.10', '3.10', data-option-for-python-module-custom: false]
            - ['3.12', '3.12', data-option-for-python-module-custom: false, data-option-for-python-module-legacy: false]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      select('3.12', from: bc_ele_id('python_version'))

      select('Custom module', from: bc_ele_id('python_module'))
      assert_equal('', find_value('python_version'))

      # 3.12 can't be selected again, so the first visible option is selected
      select('Legacy python', from: bc_ele_id('python_module'))
      assert_equal('display: none;', find_option_style('python_version', '3.12'))
      assert_equal('3.10', find_value('python_version'))
    end
  end

  test 'data-option-for- selects the previous option again when options are shown after all were hidden' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - python_module
        - python_version
      attributes:
        python_module:
          widget: select
          options:
            - ['python', 'python']
            - ['Custom module', 'custom']
            - ['Custom path', 'custom_path']
        python_version:
          widget: select
          options:
            - ['3.10', '3.10', data-option-for-python-module-custom: false, data-option-for-python-module-custom-path: false]
            - ['3.12', '3.12', data-option-for-python-module-custom: false, data-option-for-python-module-custom-path: false]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      select('3.12', from: bc_ele_id('python_version'))

      select('Custom module', from: bc_ele_id('python_module'))
      assert_equal('', find_value('python_version'))

      # nothing is selected now, and this change should not lose the remembered selection
      select('Custom path', from: bc_ele_id('python_module'))
      assert_equal('', find_value('python_version'))

      # 3.12 is selected again instead of falling back to the first option
      select('python', from: bc_ele_id('python_module'))
      assert_equal('3.12', find_value('python_version'))
    end
  end
  
  test 'form element headers support markdown and html' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # Span exists (HTML works).
    assert_selector(class: 'test_form_element_header', text: 'Some text in a span')
    header_span = find(class: 'test_form_element_header', text: 'Some text in a span')
    # Markdown element exists (## => h2).
    markdown_header = header_span.find(:xpath, './/../../h2', text: 'Header using Markdown')
    # Header precedes its form element.
    markdown_header.first(:xpath, './/following-sibling::div').find(id: 'batch_connect_session_context_node_type')
  end

  test 'attribute headers strip script tags' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster: owens
        form:
          - node_type
        attributes:
          node_type:
            widget: "select"
            options:
              - standard
              - ['gpu', 'gpu', data-exclusive-option-for-cluster-owens: true]
            header: |
              <div name='node_type_header'>
                <script>window.alert('shouldnt alert');</script>
              </div>
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')

      # this will not be text on the DOM if it's an actual <script> tag
      text = find('[name="node_type_header"]').text
      assert_equal("window.alert('shouldnt alert');", text)
    end
  end

  test 'global_bc_num_hours is same as bc_num_hours' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_bc_num_hours
      HEREDOC

      Pathname.new("#{dir}/app/").tap { |p| FileUtils.mkdir_p(p) }.join('form.yml').write(form)
      visit(new_batch_connect_session_context_url('sys/app'))

      # the element does not have global_ prefix.
      # it's a number (default is text_field) and has the correct name.
      ele = find("##{bc_ele_id('bc_num_hours')}")
      assert_equal(ele[:type], 'number')
      assert_equal(ele[:name], 'batch_connect_session_context[bc_num_hours]')
    end
  end

  test 'global_bc_num_hours will respond to attributes if no ondemand.d config' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_bc_num_hours
        attributes:
          global_bc_num_hours:
            min: 2
            max: 10
            value: 5
      HEREDOC

      Pathname.new("#{dir}/app/").tap { |p| FileUtils.mkdir_p(p) }.join('form.yml').write(form)
      visit(new_batch_connect_session_context_url('sys/app'))

      # the element does not have global_ prefix.
      # it's a number (default is text_field) and has the correct name.
      ele = find("##{bc_ele_id('bc_num_hours')}")
      assert_equal(ele[:type], 'number')
      assert_equal(ele[:name], 'batch_connect_session_context[bc_num_hours]')
      assert_equal(ele[:min], '2')
      assert_equal(ele[:max], '10')
      assert_equal(ele[:value], '5')
    end
  end

  test 'global_bc_num_hours will use attributes over global config' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      Configuration.stubs(:config).returns({ 
        global_bc_form_items: {
          global_bc_num_hours: {
            label: 'New Label',
            min: 100,
            max: 500,
            value: 250
          }
        }
      })

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_bc_num_hours
        attributes:
          global_bc_num_hours:
            min: 2
            max: 10
            value: 5
      HEREDOC

      Pathname.new("#{dir}/app/").tap { |p| FileUtils.mkdir_p(p) }.join('form.yml').write(form)
      visit(new_batch_connect_session_context_url('sys/app'))

      # the element does not have global_ prefix.
      # it's a number (default is text_field) and has the correct name.
      ele = find("##{bc_ele_id('bc_num_hours')}")
      assert_equal(ele[:type], 'number')
      assert_equal(ele[:name], 'batch_connect_session_context[bc_num_hours]')

      label = find("label[for='#{bc_ele_id('bc_num_hours')}']")

      # these values came from the attributes section of the form.yml
      assert_equal(ele[:min], '2')
      assert_equal(ele[:max], '10')
      assert_equal(ele[:value], '5')

      # but label is from the global setting.
      assert_equal(label.text, 'New Label')
    end
  end

  test 'global_bc_num_hours is bc_num_hours set globally' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      Configuration.stubs(:config).returns({ 
        global_bc_form_items: {
          global_bc_num_hours: {
            label: 'New Label',
            min: 100,
            max: 500,
            value: 250
          }
        }
      })

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - global_bc_num_hours
      HEREDOC

      Pathname.new("#{dir}/app/").tap { |p| FileUtils.mkdir_p(p) }.join('form.yml').write(form)
      visit(new_batch_connect_session_context_url('sys/app'))

      # the element does not have global_ prefix.
      # it's a number (default is text_field) and has the correct name.
      ele = find("##{bc_ele_id('bc_num_hours')}")
      assert_equal(ele[:type], 'number')
      assert_equal(ele[:name], 'batch_connect_session_context[bc_num_hours]')

      label = find("label[for='#{bc_ele_id('bc_num_hours')}']")

      # these values came from the the ondemand.d configuration
      assert_equal(ele[:min], '100')
      assert_equal(ele[:max], '500')
      assert_equal(ele[:value], '250')

      # but label is from the global setting.
      assert_equal(label.text, 'New Label')
    end
  end

  test 'empty string values in select widgets hide' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - select_that_hides
          - thing_to_hide_or_show
        attributes:
          select_that_hides:
            widget: select
            options:
              - ["None", "", data-hide-thing-to-hide-or-show: true]
              - ["Some", "some"]
          thing_to_hide_or_show:
            header: |
              ## Hidden field header
              This header should always remain visible.
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # None is selected by default and 'thing_to_hide_or_show' is hidden
      assert_equal('', find_value('select_that_hides'))
      header = find('h2', text: 'Hidden field header')
      assert header.visible?, 'Header should remain visible while the field is hidden'
      refute(find("##{bc_ele_id('thing_to_hide_or_show')}", visible: :hidden).visible?)

      # now choose 'some' and 'thing_to_hide_or_show' is visible
      select('Some', from: bc_ele_id('select_that_hides'))
      assert header.visible?, 'Header should remain visible after the field is shown'
      assert(find("##{bc_ele_id('thing_to_hide_or_show')}").visible?)
    end
  end

  test 'batch connect app list popover renders markdown formatting' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    app_link = find('a.list-group-item', text: /[Jj]upyter/, visible: :all)
    app_link.hover
    popover_id = app_link['aria-describedby']
    assert_selector("div##{popover_id}")

    # assert markdown html
    expected_html = <<~HEREDOC
    <h1>Header 1</h1>

    <h2>Header 2</h2>

    <h3>Header 3</h3>

    <p><strong>Bold text</strong> <em>Italic text</em> plain text <a href=\"www.example.com\">link text</a>
    1. Numbered
    2. Lists</p>

    <ul>
    <li>Bullets</li>
    <li>Like</li>
    <li>These</li>
    <li>Items</li>
    </ul>
    
    <p><!-- we omit images since they are not recommended in popops -->
    <code>code-font</code></p>

    <pre><code>code block
    </code></pre>
    HEREDOC
    
    assert_equal expected_html, find("div##{popover_id} div.ood-appkit.markdown")['innerHTML']
  end

  test 'interactive app popovers meet wcag guidelines' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    app_link = find('a.list-group-item', text: /[Jj]upyter/, visible: :all)
    app_link.hover

    popover_id = app_link['aria-describedby']
    assert_selector("div##{popover_id}", visible: true)

    # hoverable
    find("div##{popover_id}").hover
    assert_selector("div##{popover_id}", visible: true)

    app_link.hover
    assert_selector("div##{popover_id}", visible: true)

    #dismissable
    app_link.send_keys(:escape)
    refute_selector("div##{popover_id}")

    # removes when hover leaves
    find('form').hover
    app_link.hover
    popover_id = app_link['aria-describedby']
    assert_selector("div##{popover_id}", visible: true)

    # send pointer and focus somewhere else
    all('form select').first.hover.click
    refute_selector("div##{popover_id}")
  end

  test 'app that needs escape sequences' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
      ---
      cluster:  
      - oakley
      form:
        - software
        - node_type
        - gpu_type
      attributes:
        software:
          widget: select
          options:
            - ruby
            - python
        node_type:
          widget: select
          options:
            - regular
            - [ "broken option '", broken, data-exclusive-option-for-software-python: true ]
        gpu_type:
          widget: select
          options:
            - good
            - [ better, better, data-exclusive-option-for-node-type-broken: true ]
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal('ruby', find_value('software'))
      assert_equal('regular', find_value('node_type'))
      assert_equal('good', find_value('gpu_type'))
      assert_equal('display: none;', find_option_style('node_type', 'broken'))
      assert_equal('display: none;', find_option_style('gpu_type', 'better'))

      # select python and broken node type is available
      select('python', from: bc_ele_id('software'))
      assert_equal('', find_option_style('node_type', 'broken'))

      # select broken node and better gpu type is available
      select('broken option \'', from: bc_ele_id('node_type'))
      assert_equal('', find_option_style('gpu_type', 'better'))

      # flip back to ruby and get defaults back
      select('ruby', from: bc_ele_id('software'))
      assert_equal('ruby', find_value('software'))
      assert_equal('regular', find_value('node_type'))
      assert_equal('good', find_value('gpu_type'))
      assert_equal('display: none;', find_option_style('node_type', 'broken'))
      assert_equal('display: none;', find_option_style('gpu_type', 'better'))
    end
  end

  test 'enumerable overrides display correctly as text fields' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
      ---
      cluster:
      - oakley
      form:
        - partition
        - filter
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # previously these would be something like '#<Enumerator:0x00007f0ea4430788>'
      assert_equal('', find_value('partition'))
      assert_equal('', find_value('filter'))
    end
  end

  test 'enumerable overrides can be checkboxes and select' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
      ---
      cluster:
      - oakley
      form:
        - partition
        - filter
      attributes:
        partition:
          widget: select
          options:
            - 'a'
            - 'b'
        filter:
          widget: check_box
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      filter = find("##{bc_ele_id('filter')}")
      partition = find("##{bc_ele_id('partition')}")

      assert_equal('1', filter.value)
      assert_equal('input', filter.tag_name)
      assert_equal('checkbox', filter[:type])
      assert_equal('a', partition.value)
      assert_equal('select', partition.tag_name)
    end
  end

  test 'grouped form items work' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - [
              first_group_item,
              second_group_item
            ]
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # wrappers are columns in a row.
      ['first_group_item', 'second_group_item'].each do |item|
        wrapper = find("##{bc_ele_id(item)}_wrapper")
        parent = wrapper.find(:xpath, '..')

        assert_equal('col', wrapper[:class])
        assert_equal('row', parent[:class])
      end
    end
  end

  test 'grouped form items can be hidden' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - hide_items
          - [
              first_group_item,
              second_group_item
            ]
        attributes:
          hide_items:
            widget: check_box
            html_options:
              data-hide-first-group-item-when-checked: true
              data-hide-second-group-item-when-un-checked: true
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_unchecked_field('Hide Items')
      refute(find("##{bc_ele_id('second_group_item')}", visible: :hidden).visible?)
      assert(find("##{bc_ele_id('first_group_item')}").visible?)

      # check to hide and they flip
      check('Hide Items')
      assert(find("##{bc_ele_id('second_group_item')}").visible?)
      refute(find("##{bc_ele_id('first_group_item')}", visible: :hidden).visible?)
    end
  end

  test 'help does not include dangerous tags while preserving safe tags' do
    Dir.mktmpdir do |dir|
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))

      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - test_item
        attributes:
          test_item:
            help: |
              # A header
              <script>window.alert('hello');</script>
              <a href="https://github.com/OSC/ondemand">an html anchor</a>
              [a markdown anchor](https://github.com/OSC/ondemand)
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # note there's no <script> tag here.
      expected_html = <<~HEREDOC
        <h1>A header</h1>

        window.alert('hello');

        <p><a href="https://github.com/OSC/ondemand">an html anchor</a>
        <a href="https://github.com/OSC/ondemand">a markdown anchor</a></p>
      HEREDOC

      help_html = find("##{bc_ele_id('test_item')}_wrapper small")['innerHTML']
      assert_equal(expected_html, help_html)
    end
  end
end
