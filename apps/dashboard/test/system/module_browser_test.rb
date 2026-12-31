# frozen_string_literal: true

require 'application_system_test_case'

class ModuleBrowserTest < ApplicationSystemTestCase
  MODULE_BTN_SELECT = '.module-card button[data-bs-toggle="collapse"]'

  def fixture_dir
    "#{Rails.root}/test/fixtures/modules/"
  end

  def results_text(count)
    "Showing #{count} results"
  end

  setup do
    stub_sys_apps
  end

  test 'searching by module name filters results' do
    with_modified_env({ OOD_MODULE_FILE_DIR: fixture_dir }) do
      visit module_browser_url
      initial_count = all('.module-card').count
      
      fill_in 'module_search', with: 'gcc'
      assert_selector('#module_results_count', text: results_text(2))

      all('.module-card', visible: true).each do |card|
        module_name = card['data-name'].downcase
        assert module_name.include?('gcc'), "Expected #{module_name} to include 'gcc'"
      end
      
      fill_in 'module_search', with: ''
      assert_selector('#module_results_count', text: results_text(initial_count))
      
      final_count = all('.module-card', visible: true).count
      assert_equal initial_count, final_count
    end
  end

  test 'filtering by cluster only shows supported modules' do
    with_modified_env({ OOD_MODULE_FILE_DIR: fixture_dir }) do
      visit module_browser_url
      
      cluster_options = all('#cluster_filter option').to_a
      initial_count = all('.module-card', visible: true).count
      
      first_cluster = cluster_options[1]
      cluster_id = first_cluster.value
      
      select first_cluster.text, from: 'cluster_filter'
      
      all('.module-card', visible: true).each do |card|
        clusters = card['data-clusters'].split(',')
        assert clusters.include?(cluster_id), "Module should have #{cluster_id} in its cluster list"
      end

      select 'All Clusters', from: 'cluster_filter'
      
      final_count = all('.module-card', visible: true).count
      assert_equal initial_count, final_count
    end
  end

  test 'module button expands and collapses the module details' do
    with_modified_env({ OOD_MODULE_FILE_DIR: fixture_dir }) do
      visit module_browser_url

      first_module = find(MODULE_BTN_SELECT, match: :first)
      collapse_id = first_module['data-bs-target']
      
      assert_selector("#{collapse_id}", visible: :hidden)
      
      first_module.click
      assert_selector("#{MODULE_BTN_SELECT}.active")
      assert_selector("#{collapse_id}", visible: :visible)
      
      first_module.click
      assert_selector("#{MODULE_BTN_SELECT}.collapsed")
      assert_selector("#{collapse_id}", visible: :hidden)
    end
  end

  test 'selecting a version updates the load command' do
    with_modified_env({ OOD_MODULE_FILE_DIR: fixture_dir }) do
      visit module_browser_url
      
      first_module = find(MODULE_BTN_SELECT, match: :first)
      first_module.click

      assert_selector("#{MODULE_BTN_SELECT}.active")
      version_button = find('button[data-role="selectable-version"]:not(.active)', match: :first)
      module_name = version_button['data-module']
      version = version_button['data-version']
      dependencies = JSON.parse(version_button['data-dependencies']).first

      version_button.click
      assert version_button.matches_css?('.active')
      
      load_cmd = find('[data-role="module-load-command"]')
      expected_text = ['module load', *dependencies, "#{module_name}/#{version}"].join(' ')
      assert_equal expected_text, load_cmd.text.strip
    end
  end

  test 'updates results count when filtering' do
    with_modified_env({ OOD_MODULE_FILE_DIR: fixture_dir }) do
      visit module_browser_url
      initial_count = all('.module-card', visible: true).count
      initial_count_text = find('#module_results_count').text

      assert_equal "Showing #{initial_count} results", initial_count_text
      
      fill_in 'module_search', with: 'nonexistent_module'
      assert_selector('#module_results_count', text: results_text(0))
    end
  end

  test 'expanding a module selects the latest version' do
    stub_modules(
      HpcModule.new('gcc', version: '9.1.0', cluster: 'owens'),
      HpcModule.new('gcc', version: '12.3.0', cluster: 'oakley'),
      HpcModule.new('gcc', version: '10.3.0', cluster: 'owens')
    )
    visit module_browser_url
    toggle_module('gcc')

    assert_selected_version('12.3.0')
    assert_dependencies('None')
    assert_load_command('module load gcc/12.3.0')
  end

  test 'expanding a module selects a version from the filtered cluster' do
    stub_modules(
      HpcModule.new('gcc', version: '9.1.0', cluster: 'owens'),
      HpcModule.new('gcc', version: '12.3.0', cluster: 'oakley')
    )
    visit module_browser_url
    select 'Owens', from: 'cluster_filter'
    toggle_module('gcc')

    assert_selected_version('9.1.0')
    assert_load_command('module load gcc/9.1.0')
  end

  test 'expanding a module again keeps the selected version' do
    stub_modules(
      HpcModule.new('gcc', version: '9.1.0', cluster: 'owens'),
      HpcModule.new('gcc', version: '12.3.0', cluster: 'owens')
    )
    visit module_browser_url
    toggle_module('gcc')
    click_button '9.1.0'

    toggle_module('gcc')
    assert_no_selector('.module-card .collapse.show')
    toggle_module('gcc')

    assert_selected_version('9.1.0')
    assert_load_command('module load gcc/9.1.0')
  end

  test 'a single dependency option is always in the load command' do
    stub_modules(
      HpcModule.new('hdf5', version: '1.14', dependencies: [['gcc/12.3.0', 'openmpi/5.0.2']], cluster: 'owens')
    )
    visit module_browser_url
    toggle_module('hdf5')

    assert_dependencies('gcc/12.3.0 + openmpi/5.0.2')
    assert_load_command('module load gcc/12.3.0 openmpi/5.0.2 hdf5/1.14')
  end

  test 'one of many dependency options is always selected' do
    stub_modules(
      HpcModule.new('openmpi', version: '4.1', cluster: 'owens'),
      HpcModule.new('openmpi', version: '5.0.2', dependencies: [['gcc/12.3.0']], cluster: 'owens'),
      HpcModule.new('openmpi', version: '5.0.2', dependencies: [['intel/2021.10.0']], cluster: 'owens')
    )
    visit module_browser_url
    toggle_module('openmpi')

    assert_dependencies('gcc/12.3.0', 'intel/2021.10.0')
    assert_load_command('module load gcc/12.3.0 openmpi/5.0.2')

    choose 'intel/2021.10.0'
    assert_load_command('module load intel/2021.10.0 openmpi/5.0.2')

    # dependencies from the previous version are not kept around
    click_button '4.1'
    assert_dependencies('None')
    assert_load_command('module load openmpi/4.1')
  end

  test 'none is an option when the module can also be loaded without dependencies' do
    stub_modules(
      HpcModule.new('intel', version: '18.0.3', dependencies: [['ime/1.1']], cluster: 'owens'),
      HpcModule.new('intel', version: '18.0.3', cluster: 'owens')
    )
    visit module_browser_url
    toggle_module('intel')

    assert_dependencies('None', 'ime/1.1')
    assert_load_command('module load intel/18.0.3')

    choose 'ime/1.1'
    assert_load_command('module load ime/1.1 intel/18.0.3')
  end

  private

  def stub_modules(*modules)
    HpcModule.stubs(:all).returns(modules)
  end

  # Clicks can miss while the card is still moving, so wait for the transitions to finish.
  def toggle_module(name)
    find("button[data-bs-target='#collapse_#{name}']").click
    page.document.synchronize(Capybara.default_max_wait_time, errors: [Capybara::ExpectationNotMet]) do
      moving = page.evaluate_script('document.getAnimations().length').positive?
      raise Capybara::ExpectationNotMet, "#{name} is still moving" if moving
    end
  end

  def assert_selected_version(version)
    assert_selector('button[data-role="selectable-version"].active', exact_text: version, count: 1)
  end

  # Asserts that only these options are shown and that the first one is selected.
  def assert_dependencies(*options)
    assert_checked_field(options.first)
    assert_equal(options, all('[data-role="module-dependencies"] label').map(&:text))
  end

  def assert_load_command(command)
    assert_selector('[data-role="module-load-command"]', exact_text: command)
  end
end
