# frozen_string_literal: true

require 'application_system_test_case'
require 'ood_core/job/adapters/slurm'

class BatchConnectTest < ApplicationSystemTestCase
  def setup
    stub_sys_apps
    stub_user
    Configuration.stubs(:bc_dynamic_js).returns(true)
    Configuration.stubs(:bc_dynamic_js?).returns(true) # stub the alias too
  end

  def stub_git(dir)
    Open3.stubs(:capture3)
         .with('git', 'describe', '--always', '--tags', chdir: dir)
         .returns(['1.2.3', '', exit_success])
  end

  def make_bc_app(dir, form, scontrol: true, sacctmgr: true)
    SysRouter.stubs(:base_path).returns(Pathname.new(dir))
    app_dir = "#{dir}/app".tap { |d| Dir.mkdir(d) }
    stub_scontrol if scontrol
    stub_sacctmgr if sacctmgr
    stub_git(app_dir)
    Pathname.new(app_dir).join('form.yml').write(form)
  end

  def stub_good_launch(dir)
    Configuration.stubs(:user_settings_file).returns(Pathname.new("#{dir}/settings.yml"))
    BatchConnect::Session.any_instance.stubs(:save).returns(true)
    BatchConnect::Session.any_instance.stubs(:job_id).returns('job-id-123')
    BatchConnect::Session.stubs(:cache_root).returns(Pathname.new(dir))
    OodCore::Job::Adapters::Slurm.any_instance
                                 .stubs(:info)
                                 .returns(OodCore::Job::Info.new(id: 'job-id-123', status: :running))
  end

  test 'cluster choice changes node types' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # select oakley and 2 node types should be hidden
    select('Oakley', from: bc_ele_id('cluster'))

    # FIXME: no idea why .visible? doesn't work here. Selenium/chrome native still shows element as visible?
    assert_equal 'display: none;', find_option_style('node_type', 'advanced')
    assert_equal 'display: none;', find_option_style('node_type', 'hugemem')

    # select owens and now they're available
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal '', find_option_style('node_type', 'advanced')
    assert_equal '', find_option_style('node_type', 'hugemem')
  end

  test 'cluster names with dashes and underscores work with data-option-for attributes' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # select Next Gen Ascend and hugemem/advanced node types should be hidden
    select('X Nextgen Ascend', from: bc_ele_id('cluster'))

    assert_equal 'display: none;', find_option_style('node_type', 'advanced')
    assert_equal 'display: none;', find_option_style('node_type', 'hugemem')

    # select owens and now they're available
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal '', find_option_style('node_type', 'advanced')
    assert_equal '', find_option_style('node_type', 'hugemem')
  end

  test 'node type choice changes python versions' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # select python 2.7 to initialize things
    select('Owens', from: bc_ele_id('cluster'))
    select('any', from: bc_ele_id('node_type'))
    select('2.7', from: bc_ele_id('python_version'))
    assert_equal '', find_option_style('python_version', '2.7')

    # now switch node type and find that 2.7, and more, are hidden and 3.6 is the choice now
    select('advanced', from: bc_ele_id('node_type'))
    assert_equal 'display: none;', find_option_style('python_version', '2.7')
    assert_equal 'display: none;', find_option_style('python_version', '3.1')
    assert_equal 'display: none;', find_option_style('python_version', '3.2')
    assert_equal '3.6', find("##{bc_ele_id('python_version')}").value
  end

  test 'changing node type changes mins & maxs' do
    # max starts out at 7
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    select('Owens', from: bc_ele_id('cluster'))

    # change the node type and we should have some new min/max & value
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 28, find_max('bc_num_slots')
    assert_equal 2, find_min('bc_num_slots')
    assert_equal '2', find_value('bc_num_slots')

    select('hugemem', from: bc_ele_id('node_type'))
    assert_equal 42, find_max('bc_num_slots')
    assert_equal 42, find_min('bc_num_slots')
    assert_equal '42', find_value('bc_num_slots')
  end

  test 'clamping works on maxes' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 'any', find_value('node_type')

    # put the max for 'any'
    fill_in bc_ele_id('bc_num_slots'), with: 7

    # now toggle to gpu. Max is 28 and the value is 28
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 28, find_max('bc_num_slots')
    assert_equal '28', find_value('bc_num_slots')
  end

  test 'clamping works on mins' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 'any', find_value('node_type')

    # put the min for 'any'
    fill_in bc_ele_id('bc_num_slots'), with: 3

    # now toggle to gpu. min is 2 and the value is 2
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 2, find_min('bc_num_slots')
    assert_equal '2', find_value('bc_num_slots')
  end

  test 'clamping shifts left' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # setup to start with same
    select('same', from: bc_ele_id('node_type'))
    assert_equal 200, find_max('bc_num_slots')
    assert_equal 100, find_min('bc_num_slots')

    # less than current max, but greater than the next choices'
    fill_in bc_ele_id('bc_num_slots'), with: 150

    # toggle back to 'gpu' and it should clamp to 150 down to 28
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 28, find_max('bc_num_slots')
    assert_equal '28', find_value('bc_num_slots')
  end

  test 'clamping shifts right' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # start with defaults
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 'any', find_value('node_type')

    # not the max, but less than the next choices'
    fill_in bc_ele_id('bc_num_slots'), with: 18

    # toggle back to 'oakley' and it should clamp 18 up to 100 (same's minimum)
    select('same', from: bc_ele_id('node_type'))
    assert_equal 100, find_min('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')
  end

  test 'changing the cluster changes max' do
    # max starts out at 7
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 7, find_max('bc_num_slots')
    select('Owens', from: bc_ele_id('cluster'))

    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 28, find_max('bc_num_slots')

    # changing the cluster changes the max
    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal 40, find_max('bc_num_slots')
  end

  test 'cluster names with dashes and underscores work with min/max attributes' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # select Next Gen Ascend cluster
    select('X Nextgen Ascend', from: bc_ele_id('cluster'))

    select('any', from: bc_ele_id('node_type'))
    assert_equal 5, find_min('bc_num_slots')
    assert_equal 10, find_max('bc_num_slots')

    # with 'gpu' node type, check min/max for Next Gen Ascend
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 4, find_min('bc_num_slots')
    assert_equal 32, find_max('bc_num_slots')
    assert_equal 85, find_min('bc_num_hours')
    assert_equal 96, find_max('bc_num_hours')

    # verify that switching back to a non-dashed cluster still works
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal 2, find_min('bc_num_slots')
    assert_equal 28, find_max('bc_num_slots')
  end

  test 'using same node sets min/max' do
    # max starts out at 7
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 7, find_max('bc_num_slots')

    select('same', from: bc_ele_id('node_type'))
    assert_equal 100, find_min('bc_num_slots')
    assert_equal 200, find_max('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')

    # toggle the cluster back and forth and it's still the same
    select('Oakley', from: bc_ele_id('cluster'))
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal 100, find_min('bc_num_slots')
    assert_equal 200, find_max('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')

    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal 100, find_min('bc_num_slots')
    assert_equal 200, find_max('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')
  end

  test 'can set multiple min/maxes' do
    # ensure defaults
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 1, find_min('bc_num_hours')
    assert_equal 20, find_max('bc_num_hours')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 'any', find_value('node_type')

    # changing the same node changes both bc_num_slots and bc_num_hours
    select('same', from: bc_ele_id('node_type'))
    assert_equal 100, find_min('bc_num_slots')
    assert_equal 200, find_max('bc_num_slots')
    assert_equal 444, find_min('bc_num_hours')
    assert_equal 555, find_max('bc_num_hours')
  end

  test 'several elements can set min/max' do
    # here we see that changing the node_type can set min & max on bc_num_hours
    # but changing classroom can also set min & max on bc_num_hours

    # ensure defaults
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 1, find_min('bc_num_hours')
    assert_equal 20, find_max('bc_num_hours')
    assert_equal 'any', find_value('node_type')
    assert_equal 'physics_1234', find_value('classroom')
    assert_equal 'owens', find_value('cluster')

    # changing the node type sets mins & maxes
    select('same', from: bc_ele_id('node_type'))
    assert_equal 444, find_min('bc_num_hours')
    assert_equal 555, find_max('bc_num_hours')

    select('Astronomy 5678', from: bc_ele_id('classroom'))
    assert_equal 100, find_min('bc_num_hours')
    assert_equal 110, find_max('bc_num_hours')
  end

  test 'can set multiple min/maxes with for clauses' do
    # ensure defaults
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 1, find_min('bc_num_hours')
    assert_equal 20, find_max('bc_num_hours')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 'any', find_value('node_type')
    assert_equal 'owens', find_value('cluster')

    # changing to the gpu node changes both bc_num_slots and bc_num_hours
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal 2, find_min('bc_num_slots')
    assert_equal 28, find_max('bc_num_slots')
    assert_equal 80, find_min('bc_num_hours')
    assert_equal 88, find_max('bc_num_hours')

    # change the cluster and these change again (the for clause)
    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal 3, find_min('bc_num_slots')
    assert_equal 40, find_max('bc_num_slots')
    assert_equal 90, find_min('bc_num_hours')
    assert_equal 99, find_max('bc_num_hours')
  end

  test 'nothing applied to broken node type' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal '3', find_value('bc_num_slots')
    select('broken', from: bc_ele_id('node_type'))

    # changing clusters does nothing.
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal '3', find_value('bc_num_slots')

    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal 7, find_max('bc_num_slots')
    assert_equal 3, find_min('bc_num_slots')
    assert_equal '3', find_value('bc_num_slots')

    # choose same to get a min & max set. Change back to
    # broken and we keep the same min & max from same.
    # TODO this is _current_ behaviour, will probably break
    select('same', from: bc_ele_id('node_type'))
    assert_equal 200, find_max('bc_num_slots')
    assert_equal 100, find_min('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')
    select('broken', from: bc_ele_id('node_type'))
    assert_equal 200, find_max('bc_num_slots')
    assert_equal 100, find_min('bc_num_slots')
    assert_equal '100', find_value('bc_num_slots')
  end

  test 'clamp min values' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal '3', find_value('bc_num_slots')

    select('Owens', from: bc_ele_id('cluster'))
    select('gpu', from: bc_ele_id('node_type'))
    # value gets set to the new min
    assert_equal '2', find_value('bc_num_slots')

    # change clusters and it bumps up again
    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal '3', find_value('bc_num_slots')

    # edit the values, then change the cluster to ensure
    # the change overwrites the edit
    fill_in bc_ele_id('bc_num_slots'), with: 1
    assert_equal '1', find_value('bc_num_slots')
    select('Owens', from: bc_ele_id('cluster'))
    assert_equal '2', find_value('bc_num_slots')
  end

  test 'clamp max values' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal '3', find_value('bc_num_slots')
    # this tests filling values by design, bc we have to set a giant max right off the bat
    fill_in bc_ele_id('bc_num_slots'), with: 1000
    assert_equal '1000', find_value('bc_num_slots')

    select('Owens', from: bc_ele_id('cluster'))
    select('gpu', from: bc_ele_id('node_type'))
    # value gets set to the new max
    assert_equal '28', find_value('bc_num_slots')

    # change clusters and it bumps up again
    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal '40', find_value('bc_num_slots')
  end

  test 'clamp zeros' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal '0', find_value('gpus')
    assert_equal 'any', find_value('node_type')

    # change to gpu node type and 0 is clamped to 1 (gpu's min)
    select('gpu', from: bc_ele_id('node_type'))
    assert_equal '1', find_value('gpus')

    fill_in bc_ele_id('gpus'), with: 3
    assert_equal '3', find_value('gpus')

    # change back to any node type and 3 is clamped to 0 (any's min)
    select('any', from: bc_ele_id('node_type'))
    assert_equal '0', find_value('gpus')
  end

  test 'python choice sets account' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 'python27', find_value('bc_account')

    select('3.1', from: bc_ele_id('python_version'))
    assert_equal 'python31', find_value('bc_account')

    select('2.7', from: bc_ele_id('python_version'))
    assert_equal 'python27', find_value('bc_account')

    select('3.2', from: bc_ele_id('python_version'))
    assert_equal 'python32', find_value('bc_account')

    # 3.7 isn't configured to change the account, so it stays 3.2
    select('3.7', from: bc_ele_id('python_version'))
    assert_equal 'python32', find_value('bc_account')
  end

  # test case for https://github.com/OSC/ondemand/issues/2686
  test 'python choice also sets near duplicate field bc_account_other' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 'python27', find_value('bc_account')
    assert_equal 'other_account_python27', find_value('bc_account_other')

    select('3.1', from: bc_ele_id('python_version'))
    assert_equal 'python31', find_value('bc_account')
    assert_equal 'other_account_python31', find_value('bc_account_other')

    select('2.7', from: bc_ele_id('python_version'))
    assert_equal 'python27', find_value('bc_account')
    assert_equal 'other_account_python27', find_value('bc_account_other')

    select('3.2', from: bc_ele_id('python_version'))
    assert_equal 'python32', find_value('bc_account')
    assert_equal 'other_account_python32', find_value('bc_account_other')

    # 3.7 isn't configured to change the account, so it stays 3.2
    select('3.7', from: bc_ele_id('python_version'))
    assert_equal 'python32', find_value('bc_account')
    assert_equal 'other_account_python32', find_value('bc_account_other')
  end

  test 'python choice sets hidden change thing' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal '2.7', find_value('python_version')
    assert_equal 'any', find_value('node_type')
    assert_equal 'default', find_value('hidden_change_thing', visible: false)

    select('advanced', from: bc_ele_id('node_type'))
    assert_equal 'python36', find_value('hidden_change_thing', visible: false)

    select('3.6', from: bc_ele_id('python_version'))
    assert_equal 'python36', find_value('hidden_change_thing', visible: false)

    select('3.7', from: bc_ele_id('python_version'))
    assert_equal 'python37', find_value('hidden_change_thing', visible: false)

    select('4.0.nightly', from: bc_ele_id('python_version'))
    assert_equal 'python4nightly', find_value('hidden_change_thing', visible: false)
  end

  test 'inline edits dont affect updating values' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 'python27', find_value('bc_account')

    select('3.1', from: bc_ele_id('python_version'))
    assert_equal 'python31', find_value('bc_account')

    # insert some text into the field
    account_element = find("##{bc_ele_id('bc_account')}")
    account_element.send_keys ' & some typed value'
    assert_equal 'python31 & some typed value', find_value('bc_account')

    # now change it and confirm the value
    select('3.2', from: bc_ele_id('python_version'))
    assert_equal 'python32', find_value('bc_account')
  end

  test 'inline changes to hidden fields get overwritten too' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    assert_equal 'default', find_value('hidden_change_thing')

    select('3.7', from: bc_ele_id('python_version'))
    assert_equal 'python37', find_value('hidden_change_thing', visible: false)

    update_script = <<~JAVASCRIPT
      let ele = document.getElementById('batch_connect_session_context_hidden_change_thing');
      ele.value = 'some new value';
    JAVASCRIPT

    execute_script(update_script)
    assert_equal 'some new value', find_value('hidden_change_thing', visible: false)

    select('4.0.nightly', from: bc_ele_id('python_version'))
    assert_equal 'python4nightly', find_value('hidden_change_thing', visible: false)
  end

  test 'session responds to cluster in cache that no longer exists' do
    Dir.mktmpdir('bc_old_cluster_removed_test') do |tmpdir|
      OodAppkit.stubs(:dataroot).returns(Pathname.new(tmpdir.to_s))

      File.open("#{BatchConnect::Session.cache_root}/sys_bc_jupyter.json", 'w+') do |cache_json|
        cache_json.write({ cluster: 'old' }.to_json)
      end

      new_cluster = OodCore::Cluster.new({ id: :new, job: { some: 'job config' } })

      # Only new cluster exists
      BatchConnect::App.any_instance.stubs(:cfg_to_clusters).returns(new_cluster)
      OodAppkit.stubs(:clusters).returns([new_cluster])

      visit new_batch_connect_session_context_url('sys/bc_jupyter')
      assert_equal 'new', find_value('cluster')
    end
  end

  test 'session responds to cluster in cache that exists but is not wanted' do
    Dir.mktmpdir('bc_old_cluster_not_configured_test') do |tmpdir|
      OodAppkit.stubs(:dataroot).returns(Pathname.new(tmpdir.to_s))

      File.open("#{BatchConnect::Session.cache_root}/sys_bc_jupyter.json", 'w+') do |cache_json|
        cache_json.write({ cluster: 'old' }.to_json)
      end

      new_cluster = OodCore::Cluster.new({ id: :new, job: { some: 'job config' } })
      old_cluster = OodCore::Cluster.new({ id: :old, job: { some: 'job config ' } })

      # Both clusters exist, but only new one is valid
      BatchConnect::App.any_instance.stubs(:cfg_to_clusters).returns(new_cluster)
      OodAppkit.stubs(:clusters).returns([new_cluster, old_cluster])

      visit new_batch_connect_session_context_url('sys/bc_jupyter')
      assert_equal 'new', find_value('cluster')
    end
  end

  test 'sessions respond to cache file' do
    Dir.mktmpdir('bc_cache_test') do |tmpdir|
      OodAppkit.stubs(:dataroot).returns(Pathname.new(tmpdir.to_s))

      visit new_batch_connect_session_context_url('sys/bc_jupyter')
      assert_equal 'owens', find_value('cluster')
      assert_equal 'any', find_value('node_type')
      assert_equal '2.7', find_value('python_version')

      File.open("#{BatchConnect::Session.cache_root}/sys_bc_jupyter.json", 'w+') do |cache_json|
        cache_json.write({ cluster: 'oakley', node_type: 'gpu', python_version: '3.2' }.to_json)
      end

      visit new_batch_connect_session_context_url('sys/bc_jupyter')
      assert_equal 'oakley', find_value('cluster')
      assert_equal 'gpu', find_value('node_type')
      assert_equal '3.2', find_value('python_version')
    end
  end

  test 'hiding cuda version' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # default is any, so we can't see cuda_version
    assert_equal 'any', find_value('node_type')
    assert !find("##{bc_ele_id('cuda_version')}", visible: false).visible?

    # select gpu and you can
    select('gpu', from: bc_ele_id('node_type'))
    assert find("##{bc_ele_id('cuda_version')}").visible?

    # toggle back to 'same' and it's gone
    select('same', from: bc_ele_id('node_type'))
    assert !find("##{bc_ele_id('cuda_version')}", visible: false).visible?
  end

  # similar to the use case above, but for https://github.com/OSC/ondemand/issues/1666
  test 'hiding a second option' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # default is any, so we can't see cuda_version or advanced_options
    assert_equal 'any', find_value('node_type')
    assert !find("##{bc_ele_id('cuda_version')}", visible: false).visible?
    assert !find("##{bc_ele_id('advanced_options')}", visible: false).visible?

    # gpu shows both cuda_version and advanced_options
    select('gpu', from: bc_ele_id('node_type'))
    assert find("##{bc_ele_id('cuda_version')}").visible?
    assert find("##{bc_ele_id('advanced_options')}").visible?

    # toggle back to 'same' and both are gone
    select('same', from: bc_ele_id('node_type'))
    assert !find("##{bc_ele_id('cuda_version')}", visible: false).visible?
    assert !find("##{bc_ele_id('advanced_options')}", visible: false).visible?

    # now select advanced and cuda is hidden, but advanced is shown
    select('advanced', from: bc_ele_id('node_type'))
    assert !find("##{bc_ele_id('cuda_version')}", visible: false).visible?
    assert find("##{bc_ele_id('advanced_options')}").visible?
  end

  # Helper function allowing us to easily test all of the possible hideable elements
  def data_hide_checkbox_test(form, checkbox_id, hidden_id, default_is_hidden)
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      refute(find("##{bc_ele_id(checkbox_id)}").checked?)
      check_visibility(hidden_id, default_is_hidden)

      # check the checkbox, and 'gpus' is visible
      check(bc_ele_id(checkbox_id))
      check_visibility(hidden_id, !default_is_hidden)

      # un-check the checkbox, and 'gpus' is back to being hidden
      uncheck(bc_ele_id(checkbox_id))
      check_visibility(hidden_id, default_is_hidden)
    end
  end

  def check_visibility(hidden_id, expect_hidden)
    if expect_hidden
      refute(find("##{bc_ele_id(hidden_id)}", visible: :hidden).visible?)
    else
      assert(find("##{bc_ele_id(hidden_id)}").visible?)
    end
  end

  test 'hiding number field using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'number_field'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', false)
  end

  test 'hiding number field using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'number_field'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', true)
  end

  test 'hiding text area using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'text_area'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', false)
  end

  test 'hiding text area using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'text_area'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', true)
  end

  test 'hiding select using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'select'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', false)
  end

  test 'hiding select using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'select'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', true)
  end

  test 'hiding check box using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'check_box'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', false)
  end

  test 'hiding check box using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'check_box'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', true)
  end

  test 'hiding radio button using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'radio'
          label: 'GPU type'
          options:
            - ["Type 1", "0"]
            - ["Type 2", "1"]
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC
    # check each radio button separately
    data_hide_checkbox_test(form, 'checkbox_test', 'gpus_0', false)
    data_hide_checkbox_test(form, 'checkbox_test', 'gpus_1', false)
  end

  test 'hiding radio button using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'radio_button'
          label: 'GPU type'
          options:
            - ["Type 1", "0"]
            - ["Type 2", "1"]
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC
    # check each radio button separately
    data_hide_checkbox_test(form, 'checkbox_test', 'gpus_0', true)
    data_hide_checkbox_test(form, 'checkbox_test', 'gpus_1', true)
  end

  test 'hiding file attachments using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - seeds
        - checkbox_test
      attributes:
        seeds:
          widget: 'file_attachments'
          label: 'Seed Files'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-seeds-when-checked: true
    HEREDOC
    data_hide_checkbox_test(form, 'checkbox_test', 'seeds', false)
  end

  test 'hiding file attachments using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - seeds
        - checkbox_test
      attributes:
        seeds:
          widget: 'file_attachments'
          label: 'Seed Files'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-seeds-when-not-checked: true
    HEREDOC
    data_hide_checkbox_test(form, 'checkbox_test', 'seeds', true)
  end

  test 'hiding path selector using check boxes based on when checked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'path_selector'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', false)
  end

  test 'hiding path selector using check boxes based on when unchecked' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - checkbox_test
      attributes:
        gpus:
          widget: 'path_selector'
        checkbox_test:
          widget: 'check_box'
          html_options:
            data:
              hide-gpus-when-not-checked: true
    HEREDOC

    data_hide_checkbox_test(form, 'checkbox_test', 'gpus', true)
  end

  test 'hiding when form element names have a shared prefix' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - cluster
        - cluster_file_system
        - checkbox_hide_cluster
        - checkbox_hide_cluster_file_system
      attributes:
        cluster:
          widget: 'text_area'
        cluster_file_system:
          widget: 'text_area'
        checkbox_hide_cluster:
          widget: 'check_box'
          html_options:
            data:
              hide-cluster-when-checked: true
        checkbox_hide_cluster_file_system:
          widget: 'check_box'
          html_options:
            data:
              hide-cluster-file-system-when-checked: true
    HEREDOC
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      refute(find("##{bc_ele_id("checkbox_hide_cluster")}").checked?)
      refute(find("##{bc_ele_id("checkbox_hide_cluster_file_system")}").checked?)
      check_visibility("cluster", false)
      check_visibility("cluster_file_system", false)

      # check the checkbox, and 'cluster' is hidden
      check(bc_ele_id("checkbox_hide_cluster"))
      check_visibility("cluster", true)
      check_visibility("cluster_file_system", false)

      # un-check the checkbox, and 'cluster' is back to being visible
      uncheck(bc_ele_id("checkbox_hide_cluster"))
      check_visibility("cluster", false)
      check_visibility("cluster_file_system", false)

      # check the checkbox, and 'cluster_file_system' is hidden
      check(bc_ele_id("checkbox_hide_cluster_file_system"))
      check_visibility("cluster", false)
      check_visibility("cluster_file_system", true)

      # un-check the checkbox, and 'cluster_file_system' is back to being visible
      uncheck(bc_ele_id("checkbox_hide_cluster_file_system"))
      check_visibility("cluster", false)
      check_visibility("cluster_file_system", false)
    end
  end

  def basic_default_hide_check_hidden(invert = false)
    if invert
      assert_selector("##{bc_ele_id('gpus')}")
      assert_text('refute this')
    else
      assert_selector("##{bc_ele_id('gpus')}", visible: :hidden)
      refute_text('refute this')
    end
  end

  def basic_hide_by_default_test(form, invert: false)
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      basic_default_hide_check_hidden(invert)

      select 'Account2', from: bc_ele_id('account')
      basic_default_hide_check_hidden(!invert)

      select 'Account3', from: bc_ele_id('account')
      basic_default_hide_check_hidden(invert)

      select 'Account4', from: bc_ele_id('account')
      basic_default_hide_check_hidden(!invert)

      select 'Account1', from: bc_ele_id('account')
      basic_default_hide_check_hidden(invert)
    end
  end

  test 'hide_by_default changes default behavior on check box' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: check_box
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
            - ['Account3', 'account3']
            - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    basic_hide_by_default_test(form)
  end

  test 'data-hide false overrides hide_by_default on check box' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: check_box
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1', data-hide-gpus: false]
            - ['Account2', 'account2']
            - ['Account3', 'account3', data-hide-gpus: false]
            - ['Account4', 'account4']
    HEREDOC
    basic_hide_by_default_test(form, invert: true)
  end

  test 'hide_by_default changes default behavior on number field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: number_field
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
            - ['Account3', 'account3']
            - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    basic_hide_by_default_test(form)
  end

  test 'data-hide false overrides hide_by_default on number field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: check_box
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1', data-hide-gpus: false]
            - ['Account2', 'account2']
            - ['Account3', 'account3', data-hide-gpus: false]
            - ['Account4', 'account4']
    HEREDOC
    basic_hide_by_default_test(form, invert: true)
  end

  test 'hide_by_default changes default behavior on radio button' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: 'radio'
          hide_by_default: true
          label: 'GPU type'
          options:
            - ["Type 1", "0"]
            - ["Type 2", "1"]
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      assert_selector("##{bc_ele_id('gpus')}",   visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_0')}", visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_1')}", visible: :hidden)

      select 'Account2', from: bc_ele_id('account')
      assert_selector("##{bc_ele_id('gpus')}")
      assert_selector("##{bc_ele_id('gpus_0')}")
      assert_selector("##{bc_ele_id('gpus_1')}")

      select 'Account1', from: bc_ele_id('account')
      assert_selector("##{bc_ele_id('gpus')}",   visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_0')}", visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_1')}", visible: :hidden)
    end
  end

  test 'data-hide false overrides hide_by_default on radio button' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: 'radio'
          hide_by_default: true
          label: 'GPU type'
          options:
            - ["Type 1", "0"]
            - ["Type 2", "1"]
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1', data-hide-gpus: false]
            - ['Account2', 'account2']
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      assert_selector("##{bc_ele_id('gpus')}")
      assert_selector("##{bc_ele_id('gpus_0')}")
      assert_selector("##{bc_ele_id('gpus_1')}")

      select 'Account2', from: bc_ele_id('account')
      assert_selector("##{bc_ele_id('gpus')}",   visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_0')}", visible: :hidden)
      assert_selector("##{bc_ele_id('gpus_1')}", visible: :hidden)

      select 'Account1', from: bc_ele_id('account')
      assert_selector("##{bc_ele_id('gpus')}")
      assert_selector("##{bc_ele_id('gpus_0')}")
      assert_selector("##{bc_ele_id('gpus_1')}")
    end
  end

  def assert_resolution_field_visibility(field, visible:)
    opts = (visible ? {} : { visible: :hidden })

    assert_selector("##{field}_group",      **opts)
    assert_selector("##{bc_ele_id(field)}", **opts)
    assert_selector("##{field}_x_field",    **opts)
    assert_selector("##{field}_y_field",    **opts)
  end

  test 'hide_by_default changes default behavior on resolution field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: resolution_field
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
            - ['Account3', 'account3']
            - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    # Test help and label first, then specific resolution_field structure
    basic_hide_by_default_test(form)

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      assert_resolution_field_visibility('gpus', visible: false)

      select 'Account2', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: true)

      select 'Account3', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: false)

      select 'Account4', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: true)

      select 'Account1', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: false)
    end
  end

  test 'data-hide false overrides hide_by_default on resolution field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: resolution_field
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
          - ['Account1', 'account1', data-hide-gpus: false]
          - ['Account2', 'account2']
          - ['Account3', 'account3', data-hide-gpus: false]
          - ['Account4', 'account4']
    HEREDOC
    # Test help and label first, then specific resolution_field structure
    basic_hide_by_default_test(form, invert: true)
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      assert_resolution_field_visibility('gpus', visible: true)

      select 'Account2', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: false)

      select 'Account3', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: true)

      select 'Account4', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: false)

      select 'Account1', from: bc_ele_id('account')
      assert_resolution_field_visibility('gpus', visible: true)
    end
  end

  test 'hide_by_default changes default behavior on select' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: select
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
          options:
            - ['Type 1']
            - ['Type 2']
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
            - ['Account3', 'account3']
            - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    basic_hide_by_default_test(form)
  end

  test 'data-hide false overrides hide_by_default on select' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: select
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
          options:
            - ['Type 1']
            - ['Type 2']
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1', data-hide-gpus: false]
            - ['Account2', 'account2']
            - ['Account3', 'account3', data-hide-gpus: false]
            - ['Account4', 'account4']
    HEREDOC
    basic_hide_by_default_test(form, invert: true)
  end

  test 'hide_by_default changes default behavior on text field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: text_field
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
          - ['Account1', 'account1']
          - ['Account2', 'account2', data-hide-gpus: false]
          - ['Account3', 'account3']
          - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    basic_hide_by_default_test(form)
  end

  test 'data-hide false overrides hide_by_default on text field' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: text_field
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
          - ['Account1', 'account1', data-hide-gpus: false]
          - ['Account2', 'account2']
          - ['Account3', 'account3', data-hide-gpus: false]
          - ['Account4', 'account4']
    HEREDOC
    basic_hide_by_default_test(form, invert: true)
  end

  test 'hide_by_default changes default behavior on path selector' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: path_selector
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1']
            - ['Account2', 'account2', data-hide-gpus: false]
            - ['Account3', 'account3']
            - ['Account4', 'account4', data-hide-gpus: false]
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      refute_text('Select Path')

      select 'Account2', from: bc_ele_id('account')
      assert_text('Select Path')

      select 'Account3', from: bc_ele_id('account')
      refute_text('Select Path')

      select 'Account4', from: bc_ele_id('account')
      assert_text('Select Path')

      select 'Account1', from: bc_ele_id('account')
      refute_text('Select Path')
    end
  end

  test 'data-hide false overrides hide_by_default on path selector' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: path_selector
          hide_by_default: true
          label: 'GPU type'
          help: 'refute this'
        account:
          widget: 'select'
          options:
            - ['Account1', 'account1', data-hide-gpus: false]
            - ['Account2', 'account2']
            - ['Account3', 'account3', data-hide-gpus: false]
            - ['Account4', 'account4']
    HEREDOC
    basic_hide_by_default_test(form, invert: true)
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      assert_text('Select Path')

      select 'Account2', from: bc_ele_id('account')
      refute_text('Select Path')

      select 'Account3', from: bc_ele_id('account')
      assert_text('Select Path')

      select 'Account4', from: bc_ele_id('account')
      refute_text('Select Path')

      select 'Account1', from: bc_ele_id('account')
      assert_text('Select Path')
    end
  end

  test 'hide_by_default data attribute is only present when true' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpus
        - account
      attributes:
        gpus:
          widget: text_field
          hide_by_default: true
        account:
          widget: text_field
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      gpus_wrapper = find("##{bc_ele_id('gpus')}_wrapper", visible: :hidden)
      account_wrapper = find("##{bc_ele_id('account')}_wrapper")

      assert_equal 'true', gpus_wrapper['data-hide-by-default']
      assert_nil account_wrapper['data-hide-by-default']
    end
  end

  test 'disable_when_hidden disables select and skips data-set while hidden' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - gpu_count
        - gpu_node_type
        - node_type
      attributes:
        gpu_count:
          widget: number_field
          value: 0
        gpu_node_type:
          widget: select
          hide_by_default: true
          disable_when_hidden: true
          options:
            - ['Type A', 'type_a', data-set-gpu-count: 2]
            - ['Type B', 'type_b', data-set-gpu-count: 4]
        node_type:
          widget: select
          options:
            - ['Standard', 'standard']
            - ['GPU', 'gpu', data-hide-gpu-node-type: false]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      assert_selector("##{bc_ele_id('gpu_node_type')}", visible: :hidden)
      assert find("##{bc_ele_id('gpu_node_type')}", visible: :hidden).disabled?
      assert_equal '0', find_value('gpu_count')

      select 'GPU', from: bc_ele_id('node_type')
      assert_selector("##{bc_ele_id('gpu_node_type')}")
      refute find("##{bc_ele_id('gpu_node_type')}").disabled?

      select 'Type B', from: bc_ele_id('gpu_node_type')
      assert_equal '4', find_value('gpu_count')

      select 'Standard', from: bc_ele_id('node_type')
      assert_selector("##{bc_ele_id('gpu_node_type')}", visible: :hidden)
      assert find("##{bc_ele_id('gpu_node_type')}", visible: :hidden).disabled?
      assert_equal '4', find_value('gpu_count')
    end
  end

  test 'data-set still applies to hidden_field widgets' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - account
        - classroom
      attributes:
        account:
          widget: hidden_field
          value: ''
        classroom:
          widget: select
          options:
            - ['Physics', 'physics', data-set-account: 'phy3005']
            - ['Astronomy', 'astronomy', data-set-account: 'ast1001']
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      account = find("##{bc_ele_id('account')}", visible: :hidden)
      assert_equal 'hidden', account[:type]
      refute account.disabled?
      assert_equal 'phy3005', find_value('account')

      select 'Astronomy', from: bc_ele_id('classroom')
      assert_equal 'ast1001', find_value('account')
      refute find("##{bc_ele_id('account')}", visible: :hidden).disabled?
    end
  end
  
  def data_help_basic_test(form)
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget_selector = '#batch_connect_session_context_hard_choice'
      assert_selector(widget_selector)
      widget = find(widget_selector)
      parent = widget.all(:xpath, 'ancestor::div[contains(@class,"mb-3")]').first

      help = parent.find(':scope > small')

      help.assert_text('Choose yes')

      select 'Second', from: 'batch_connect_session_context_group'
      help.assert_text('Choose no')

      select 'Third', from: 'batch_connect_session_context_group'
      help.assert_text('Choose whatever')

      select 'First', from: 'batch_connect_session_context_group'
      help.assert_text('Choose yes')
    end
  end

  test 'data-help sets number field help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'number_field'
    HEREDOC
    data_help_basic_test(form)
  end

  test 'data-help sets text area help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'text_area'
    HEREDOC
    data_help_basic_test(form)
  end

  test 'data-help sets select help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'select'
          options:
          - ["Yes"]
          - ["No"]
          - ["Maybe"]
    HEREDOC
    data_help_basic_test(form)
  end

  test 'data-help sets check-box area help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'check_box'
    HEREDOC
    data_help_basic_test(form)
  end

  test 'data-help sets radio button help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'radio_button'
          options:
            - ["Yes",   "1"]
            - ["No",    "0"]
            - ["Maybe", "i"]
    HEREDOC
    data_help_basic_test(form)
  end

  test 'data-help sets path selector help field when unset' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'path_selector'
    HEREDOC
    data_help_basic_test(form)
  end

  # We may want to change this behavior later, but this records current state
  test 'data-help overrides initial setting for all options' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Third',  data-help-hard-choice: 'Choose yes']
        hard_choice:
          widget: 'radio_button'
          label: 'Make your choice'
          help: 'Choose anything'
          options:
            - ["Yes",   "1"]
            - ["No",    "0"]
            - ["Maybe", "i"]
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget_selector = '#batch_connect_session_context_hard_choice'
      assert_selector(widget_selector)
      widget = find(widget_selector)
      parent = widget.find(:xpath, '..')

      help = parent.find(':scope > small')
      help.assert_text('Choose anything')

      select 'Third', from: 'batch_connect_session_context_group'
      help.assert_text('Choose yes')

      select 'First', from: 'batch_connect_session_context_group'
      help.assert_text('Choose anything')

      select 'Second', from: 'batch_connect_session_context_group'
      help.assert_text('Choose no')

      select 'First', from: 'batch_connect_session_context_group'
      help.assert_text('Choose anything')
    end
  end

  test 'data-help restores default help when option has no directive' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First',  data-help-hard-choice: 'Choose yes']
            - ['Second']
            - ['Third',  data-help-hard-choice: 'Choose whatever']
        hard_choice:
          widget: 'number_field'
          help: 'Default help text'
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget_selector = '#batch_connect_session_context_hard_choice'
      assert_selector(widget_selector)
      widget = find(widget_selector)
      parent = widget.all(:xpath, 'ancestor::div[contains(@class,"mb-3")]').first

      help = parent.find(':scope > small')
      help.assert_text('Choose yes')

      select 'Second', from: 'batch_connect_session_context_group'
      help.assert_text('Default help text')

      select 'Third', from: 'batch_connect_session_context_group'
      help.assert_text('Choose whatever')

      select 'Second', from: 'batch_connect_session_context_group'
      help.assert_text('Default help text')
    end
  end

  test 'data-help skips over malformed options' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - group
        - hard_choice
      attributes:
        group:
          widget: 'select'
          label: Membership group
          help: 'you can find your group in your personal page'
          options:
            - ['First']
            - ['Second', data-help-hard-choice: 'Choose no']
            - ['Broken', data-help-bad-widget: 'oops']
            - ['Third',  data-help-hard-choice: 'Choose yes']
        hard_choice:
          widget: 'radio_button'
          label: 'Make your choice'
          help: 'Choose anything'
          options:
            - ["Yes",   "1"]
            - ["No",    "0"]
            - ["Maybe", "i"]
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      widget_selector = '#batch_connect_session_context_hard_choice'
      assert_selector(widget_selector)
      widget = find(widget_selector)
      parent = widget.find(:xpath, '..')

      help = parent.find(':scope > small')
      help.assert_text('Choose anything')

      select 'Third', from: 'batch_connect_session_context_group'
      help.assert_text('Choose yes')

      select 'Broken', from: 'batch_connect_session_context_group'
      help.assert_text('Choose anything')

      select 'Second', from: 'batch_connect_session_context_group'
      help.assert_text('Choose no')

      select 'Broken', from: 'batch_connect_session_context_group'
      help.assert_text('Choose anything')
    end
  end

  test 'data-help responds to for-cluster value' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - node_type
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        node_type:
          widget: select
          options:
            - [
                'gpu', 'gpu',
                data-help-node-type-for-cluster-owens: 'GPU nodes on Owens',
                data-help-node-type-for-cluster-ascend: 'GPU nodes on Ascend',
              ]
            - [
                'standard', 'standard',
                data-help-node-type-for-cluster-owens: 'Standard nodes on Owens',
                data-help-node-type-for-cluster-ascend: 'Standard nodes on Ascend',
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('node_type')}_wrapper small")

      # defaults: owens + gpu
      assert_text(help, 'GPU nodes on Owens')

      select('ascend', from: bc_ele_id('cluster'))
      assert_text(help, 'GPU nodes on Ascend')

      select('standard', from: bc_ele_id('node_type'))
      assert_text(help, 'Standard nodes on Ascend')

      select('owens', from: bc_ele_id('cluster'))
      assert_text(help, 'Standard nodes on Owens')

      select('gpu', from: bc_ele_id('node_type'))
      assert_text(help, 'GPU nodes on Owens')
    end
  end

  test 'data-help can be mixed with data-help-for in the same select' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - node_type
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        node_type:
          widget: select
          options:
            - [
                'gpu-ascend', 'gpu-ascend',
                data-help-node-type: 'GPU nodes on Ascend',
                data-option-for-cluster-owens: false
              ]
            - [
                'gpu-owens', 'gpu-owens',
                data-help-node-type: 'GPU nodes on Owens',
                data-option-for-cluster-ascend: false
              ]
            - [
                'standard', 'standard',
                data-help-node-type-for-cluster-owens: 'Standard nodes on Owens',
                data-help-node-type-for-cluster-ascend: 'Standard nodes on Ascend',
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('node_type')}_wrapper small")

      # defaults: owens + gpu-owens
      assert_text(help, 'GPU nodes on Owens', exact: true)

      select('standard', from: bc_ele_id('node_type'))
      assert_text(help, 'Standard nodes on Owens', exact: true)

      select('ascend', from: bc_ele_id('cluster'))
      assert_text(help, 'Standard nodes on Ascend', exact: true)

      select('gpu-ascend', from: bc_ele_id('node_type'))
      assert_text(help, 'GPU nodes on Ascend', exact: true)

      select('owens', from: bc_ele_id('cluster'))
      assert_text(help, 'GPU nodes on Owens', exact: true)
    end
  end

  test 'data-help can be mixed with data-help-for when the for clause is first' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - node_type
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        node_type:
          widget: select
          options:
            - [
                'standard', 'standard',
                data-help-node-type-for-cluster-owens: 'Standard nodes on Owens',
                data-help-node-type-for-cluster-ascend: 'Standard nodes on Ascend',
              ]
            - [
                'gpu-ascend', 'gpu-ascend',
                data-help-node-type: 'GPU nodes on Ascend',
                data-option-for-cluster-owens: false
              ]
            - [
                'gpu-owens', 'gpu-owens',
                data-help-node-type: 'GPU nodes on Owens',
                data-option-for-cluster-ascend: false
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('node_type')}_wrapper small")

      # defaults: owens + standard
      assert_text(help, 'Standard nodes on Owens', exact: true)

      select('gpu-owens', from: bc_ele_id('node_type'))
      assert_text(help, 'GPU nodes on Owens', exact: true)

      select('standard', from: bc_ele_id('node_type'))
      assert_text(help, 'Standard nodes on Owens', exact: true)

      select('ascend', from: bc_ele_id('cluster'))
      assert_text(help, 'Standard nodes on Ascend', exact: true)

      select('gpu-ascend', from: bc_ele_id('node_type'))
      assert_text(help, 'GPU nodes on Ascend', exact: true)

      # gpu-ascend gets hidden, so it goes back to standard
      select('owens', from: bc_ele_id('cluster'))
      assert_text(help, 'Standard nodes on Owens', exact: true)
    end
  end

  test 'data-help is the default for data-help-for in the same option' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - node_type
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        node_type:
          widget: select
          options:
            - [
                'gpu', 'gpu',
                data-help-node-type: 'GPU nodes',
                data-help-node-type-for-cluster-ascend: 'GPU nodes on Ascend'
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('node_type')}_wrapper small")

      assert_text(help, 'GPU nodes', exact: true)

      select('ascend', from: bc_ele_id('cluster'))
      assert_text(help, 'GPU nodes on Ascend', exact: true)

      select('owens', from: bc_ele_id('cluster'))
      assert_text(help, 'GPU nodes', exact: true)
    end
  end

  test 'data-help-for can use different widgets in the same select' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - queue
        - node_type
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        queue:
          widget: select
          options:
            - basic
            - priority
        node_type:
          widget: select
          options:
            - [
                'gpu-ascend', 'gpu-ascend',
                data-help-node-type-for-queue-basic: 'GPU nodes on Ascend',
                data-help-node-type-for-queue-priority: 'Priority GPU nodes on Ascend',
                data-option-for-cluster-owens: false
              ]
            - [
                'gpu-owens', 'gpu-owens',
                data-help-node-type-for-queue-basic: 'GPU nodes on Owens',
                data-help-node-type-for-queue-priority: 'Priority GPU nodes on Owens',
                data-option-for-cluster-ascend: false
              ]
            - [
                'standard', 'standard',
                data-help-node-type-for-cluster-owens: 'Standard nodes on Owens',
                data-help-node-type-for-cluster-ascend: 'Standard nodes on Ascend',
              ]
            - ['any', 'any', data-help-node-type: 'Any node']
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      help = find("##{bc_ele_id('node_type')}_wrapper small")

      # defaults: owens + basic + gpu-owens
      assert_text(help, 'GPU nodes on Owens', exact: true)

      select('priority', from: bc_ele_id('queue'))
      assert_text(help, 'Priority GPU nodes on Owens', exact: true)

      select('standard', from: bc_ele_id('node_type'))
      assert_text(help, 'Standard nodes on Owens', exact: true)

      select('basic', from: bc_ele_id('queue'))
      assert_text(help, 'Standard nodes on Owens', exact: true)

      select('ascend', from: bc_ele_id('cluster'))
      assert_text(help, 'Standard nodes on Ascend', exact: true)

      select('gpu-ascend', from: bc_ele_id('node_type'))
      assert_text(help, 'GPU nodes on Ascend', exact: true)

      select('priority', from: bc_ele_id('queue'))
      assert_text(help, 'Priority GPU nodes on Ascend', exact: true)

      select('any', from: bc_ele_id('node_type'))
      assert_text(help, 'Any node', exact: true)

      select('owens', from: bc_ele_id('cluster'))
      assert_text(help, 'Any node', exact: true)
    end
  end

  test 'min & max can use different widgets in the same select' do
    form = <<~HEREDOC
      ---
      form:
        - cluster
        - queue
        - node_type
        - bc_num_hours
      attributes:
        cluster:
          widget: select
          options:
            - owens
            - ascend
        queue:
          widget: select
          options:
            - basic
            - priority
        node_type:
          widget: select
          options:
            - [
                'gpu', 'gpu',
                data-min-bc-num-hours: 1,
                data-max-bc-num-hours: 10,
                data-max-bc-num-hours-for-cluster-ascend: 20,
                data-min-bc-num-hours-for-queue-priority: 5,
              ]
            - [
                'standard', 'standard',
                data-min-bc-num-hours: 2,
                data-max-bc-num-hours: 30,
                data-max-bc-num-hours-for-queue-priority: 40,
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults: owens + basic + gpu
      assert_equal 1, find_min('bc_num_hours')
      assert_equal 10, find_max('bc_num_hours')

      select('ascend', from: bc_ele_id('cluster'))
      assert_equal 1, find_min('bc_num_hours')
      assert_equal 20, find_max('bc_num_hours')

      # min is from queue, max is from cluster
      select('priority', from: bc_ele_id('queue'))
      assert_equal 5, find_min('bc_num_hours')
      assert_equal 20, find_max('bc_num_hours')

      select('owens', from: bc_ele_id('cluster'))
      assert_equal 5, find_min('bc_num_hours')
      assert_equal 10, find_max('bc_num_hours')

      select('standard', from: bc_ele_id('node_type'))
      assert_equal 2, find_min('bc_num_hours')
      assert_equal 40, find_max('bc_num_hours')

      select('basic', from: bc_ele_id('queue'))
      assert_equal 2, find_min('bc_num_hours')
      assert_equal 30, find_max('bc_num_hours')
    end
  end

  test 'options with hyphens set min & max' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 'owens', find_value('cluster')
    assert_equal 'any', find_value('node_type')
    assert_equal 7, find_max('bc_num_slots')

    select('other-40ish-option', from: bc_ele_id('node_type'))
    assert_equal 40, find_max('bc_num_slots')

    # now change the cluster and the max changes
    select('Oakley', from: bc_ele_id('cluster'))
    assert_equal 48, find_max('bc_num_slots')
  end

  test 'options with hyphens get hidden' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 'owens', find_value('cluster')
    assert_equal 'any', find_value('node_type')
    assert_equal '2.7', find_value('python_version')

    # now switch node type and find that 2.7, and more, are hidden and 3.6 is the choice now
    # even when the options has hyphens in it
    select('other-40ish-option', from: bc_ele_id('node_type'))
    assert_equal 'display: none;', find_option_style('python_version', '2.7')
    assert_equal 'display: none;', find_option_style('python_version', '3.1')
    assert_equal 'display: none;', find_option_style('python_version', '3.2')
    assert_equal '3.6', find("##{bc_ele_id('python_version')}").value
  end

  test 'help menus get hidden' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 'any', find_value('node_type')
    find("##{bc_ele_id('bc_email_on_started')}")
    find('p', text: 'this is a help message should be hidden, sometimes', visible: true)

    select('hugemem', from: bc_ele_id('node_type'))
    find('p', text: 'this is a help message should be hidden, sometimes', visible: false)
    find("##{bc_ele_id('bc_email_on_started')}", visible: false)
  end

  test 'options that start with numbers hide other options' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal('physics_1234', find_value('classroom'))
    assert_equal('small', find_value('classroom_size'))
    assert_equal('', find_option_style('classroom_size', 'large'))

    # now change the classroom and see large disappear
    select('123ABC', from: bc_ele_id('classroom'))
    assert_equal('display: none;', find_option_style('classroom_size', 'large'))

    # select the default, and it's back.
    select('Physics 1234', from: bc_ele_id('classroom'))
    assert_equal('', find_option_style('classroom_size', 'large'))

    # now change the lowercase classroom and see large disappear again.
    select('456def', from: bc_ele_id('classroom'))
    assert_equal('display: none;', find_option_style('classroom_size', 'large'))
  end

  test 'options with numbers and slashes' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal 'physics_1234', find_value('classroom')
    assert_equal 'small', find_value('classroom_size')
    assert_equal '', find_option_style('classroom_size', 'medium')
    assert_equal '', find_option_style('classroom_size', 'large')

    # now change the classroom and see the other sizes disappear
    select('Astronomy 5678', from: bc_ele_id('classroom'))
    assert_equal 'display: none;', find_option_style('classroom_size', 'medium')
    assert_equal 'display: none;', find_option_style('classroom_size', 'large')

    # go back to default
    select('Physics 1234', from: bc_ele_id('classroom'))
    assert_equal 'physics_1234', find_value('classroom')
    assert_equal 'small', find_value('classroom_size')
    assert_equal '', find_option_style('classroom_size', 'medium')
    assert_equal '', find_option_style('classroom_size', 'large')

    # choose the option with slashes, and large and medium are gone
    select('Economics 8846', from: bc_ele_id('classroom'))
    assert_equal 'small', find_value('classroom_size')
    assert_equal 'display: none;', find_option_style('classroom_size', 'medium')
    assert_equal 'display: none;', find_option_style('classroom_size', 'large')
  end

  test 'can hide fields with numbers and characters' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults - gpus_num_v100 is hidden on page load.
    assert_equal('any', find_value('node_type'))
    refute(find("##{bc_ele_id('gpus_num_v100')}", visible: false).visible?)

    # select gpu and now it's shown.
    select('gpu', from: bc_ele_id('node_type'))
    assert(find("##{bc_ele_id('gpus_num_v100')}").visible?)
  end

  test 'options can check and uncheck' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')

    # defaults
    assert_equal('small', find_value('classroom_size'))
    refute(checked?('checkbox_test'))

    # select large and it's checked
    select('large', from: bc_ele_id('classroom_size'))
    assert(checked?('checkbox_test'))

    # back to small and it's unchanged
    select('small', from: bc_ele_id('classroom_size'))
    assert(checked?('checkbox_test'))

    # now choose medium and it's un-checked
    select('medium', from: bc_ele_id('classroom_size'))
    refute(checked?('checkbox_test'))
  end

  test 'stage errors are shown' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    err_msg = 'this is a just a test for staging error messages'
    Open3.stubs(:capture2e).raises(StandardError.new(err_msg))

    # defaults
    find('#batch_connect_session_context_launch').click
    verify_bc_alert('sys/bc_jupyter', I18n.t('dashboard.batch_connect_sessions_errors_staging'), err_msg)
  end

  test 'submit errors are shown' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    err_msg = BrokenAdapter::SUBMIT_ERR_MSG
    Open3.stubs(:capture2e).returns(['', exit_success])
    BatchConnect::Session.any_instance.stubs(:adapter).returns(BrokenAdapter.new)

    # defaults
    find('#batch_connect_session_context_launch').click
    verify_bc_alert('sys/bc_jupyter', I18n.t('dashboard.batch_connect_sessions_errors_submission'), err_msg)
  end

  test 'save errors are shown' do
    visit new_batch_connect_session_context_url('sys/bc_jupyter')
    err_msg = 'this is a just a test for staging error messages'
    BatchConnect::Session.any_instance.stubs(:stage).raises(StandardError.new(err_msg))

    # defaults
    find('#batch_connect_session_context_launch').click
    verify_bc_alert('sys/bc_jupyter', 'save', err_msg)
  end

  test 'option for allows cyclical chains of causality' do 
    form = <<~HEREDOC
      ---
      cluster: 
        - owens
      form: 
        - node_type
        - memory
        - gpu_type
      attributes:
        node_type:
          widget: select
          options:
            - ['Advanced']
            - ['Basic', data-option-for-memory-high: false, data-option-for-gpu-type-advanced: false]
        memory:
          widget: select
          options:
            - ['High', data-option-for-node-type-basic: false, data-option-for-gpu-type-advanced: false]
            - ['Medium']
        gpu_type:
          widget: select
          options:
            - ['Advanced', data-option-for-node-type-basic: false, data-option-for-memory-high: false]
            - ['None']
      HEREDOC
    
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      assert_equal('Advanced',       find_value('node_type'))
      assert_equal('',               find_option_style('node_type', 'Advanced'))
      assert_equal('display: none;', find_option_style('node_type', 'Basic'))
      assert_equal('Medium',         find_value('memory'))
      assert_equal('display: none;', find_option_style('memory', 'High'))
      assert_equal('',               find_option_style('memory', 'Medium'))
      assert_equal('Advanced',       find_value('gpu_type'))
      assert_equal('',               find_option_style('gpu_type', 'Advanced'))
      assert_equal('',               find_option_style('gpu_type', 'None'))
      
      select('None', from: bc_ele_id('gpu_type'))
      assert_equal('Advanced',       find_value('node_type'))
      assert_equal('',               find_option_style('node_type', 'Advanced'))
      assert_equal('',               find_option_style('node_type', 'Basic'))
      assert_equal('Medium',         find_value('memory'))
      assert_equal('',               find_option_style('memory', 'High'))
      assert_equal('',               find_option_style('memory', 'Medium'))
      assert_equal('None',           find_value('gpu_type'))
      assert_equal('',               find_option_style('gpu_type', 'Advanced'))
      assert_equal('',               find_option_style('gpu_type', 'None'))

      select('High', from: bc_ele_id('memory'))
      assert_equal('Advanced',       find_value('node_type'))
      assert_equal('',               find_option_style('node_type', 'Advanced'))
      assert_equal('display: none;', find_option_style('node_type', 'Basic'))
      assert_equal('High',           find_value('memory'))
      assert_equal('',               find_option_style('memory', 'High'))
      assert_equal('',               find_option_style('memory', 'Medium'))
      assert_equal('None',           find_value('gpu_type'))
      assert_equal('display: none;', find_option_style('gpu_type', 'Advanced'))
      assert_equal('',               find_option_style('gpu_type', 'None'))
      
      select('Medium', from: bc_ele_id('memory'))
      select('Basic', from: bc_ele_id('node_type'))
      assert_equal('Basic',          find_value('node_type'))
      assert_equal('',               find_option_style('node_type', 'Advanced'))
      assert_equal('',               find_option_style('node_type', 'Basic'))
      assert_equal('Medium',         find_value('memory'))
      assert_equal('display: none;', find_option_style('memory', 'High'))
      assert_equal('',               find_option_style('memory', 'Medium'))
      assert_equal('None',           find_value('gpu_type'))
      assert_equal('display: none;', find_option_style('gpu_type', 'Advanced'))
      assert_equal('',               find_option_style('gpu_type', 'None'))
    end
  end


  test 'option for allows special characters with alias' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - python_version
        - gpu_size
      attributes:
        python_version:
          widget: 'select'
          options:
            - ['3.3@2025_|b|']
            - ['3.4@2-&3']
            - ['4.0@#$%*()^!']
            - ['<>?/\\:;']
            - ['control']
        gpu_size:
          widget: 'select'
          options:
            - ['tiny',  
               data-alias-default: '3.3@2025_|b|',
               data-option-for-python-version-default: false, 
              ]
            - ['small', 
               data-alias-other-name: '3.4@2-&3',
               data-option-for-python-version-control: false, 
               data-option-for-python-version-other-name: false, 
              ]
            - ['medium',
               data-alias-strange: '<>?/\\:;',
               data-option-for-python-version-strange: false,
               data-option-for-python-version-default: false
              ]
            - ['large',
               data-alias-four: '4.0@#$%*()^!',
               data-option-for-python-version-four: false,
              ]
            - ['super',
               data-option-for-python-version-default: false,
               data-option-for-python-version-strange: false
              ]
    HEREDOC

    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # Assert defaults
      assert_selector("##{bc_ele_id('python_version')}")
      assert_equal('3.3@2025_|b|', find_value('python_version'))
      assert_equal('small', find_value('gpu_size'))

      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('',               find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))

      select('3.4@2-&3', from: "#{bc_ele_id('python_version')}")
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('',               find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('',               find_option_style('gpu_size', 'super'))

      select('4.0@#$%*()^!', from: "#{bc_ele_id('python_version')}")
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('',               find_option_style('gpu_size', 'small'))
      assert_equal('',               find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('',               find_option_style('gpu_size', 'super'))

      select('<>?/\\:;', from: "#{bc_ele_id('python_version')}")
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('',               find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))

      select('control', from: "#{bc_ele_id('python_version')}")
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('',               find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('',               find_option_style('gpu_size', 'super'))

      select('3.3@2025_|b|', from: "#{bc_ele_id('python_version')}")
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('',               find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
    end
  end

  test 'exclusive option for allows special characters with alias' do
    form = <<~HEREDOC
      ---
      cluster:
        - owens
      form:
        - account
        - python_version
        - gpu_size
      attributes:
        account:
          widget: 'select'
          options:
            - ['name_lastname@school.edu']
            - ['namelastname_school']
        python_version:
          widget: 'select'
          options:
            - ['3.3@2025_|b|']
            - ['3.4@2-&3']
            - ['4.0@#$%*()^!']
            - ['<>?/\\:;']
            - ['control']
        gpu_size:
          widget: 'select'
          options:
            - ['tiny',
                data-alias-default: '3.3@2025_|b|',
                data-exclusive-option-for-python-version-default: true 
              ]
            - ['small',
                data-alias-other-name: '3.4@2-&3',
                data-alias-shared: 'namelastname_school',
                data-exclusive-option-for-account-shared: true, 
                data-exclusive-option-for-python-version-other-name: true, 
              ]
            - ['medium',
                data-alias-strange: '<>?/\\:;',
                data-exclusive-option-for-python-version-strange: true,
              ]
            - ['large',
                data-alias-four: '4.0@#$%*()^!',
                data-exclusive-option-for-account-shared: true,
                data-exclusive-option-for-python-version-four: true,
              ]
            - ['super',
                data-alias-personal: 'name_lastname@school.edu',
                data-exclusive-option-for-account-personal: true,
                data-exclusive-option-for-python-version-default: true
              ]
    HEREDOC
    Dir.mktmpdir do |dir|
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # Assert defaults
      assert_equal('name_lastname@school.edu', find_value('account'))
      assert_equal('3.3@2025_|b|', find_value('python_version'))
      assert_equal('tiny', find_value('gpu_size'))

      # Check things hidden by default
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('',               find_option_style('gpu_size', 'super'))

      select('3.4@2-&3', from: "#{bc_ele_id('python_version')}")

      # every option is hidden, so nothing is selected
      assert_equal('', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
      
      select('4.0@#$%*()^!', from: "#{bc_ele_id('python_version')}")
      
      assert_equal('', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
      
      select('<>?/\\:;', from: "#{bc_ele_id('python_version')}")

      # medium is the only visible option, so it's selected
      assert_equal('medium', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('',               find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))

      select('namelastname_school', from: "#{bc_ele_id('account')}")
      select('3.3@2025_|b|', from: "#{bc_ele_id('python_version')}")

      assert_equal('tiny', find_value('gpu_size'))
      assert_equal('',               find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
      
      select('3.4@2-&3', from: "#{bc_ele_id('python_version')}")

      assert_equal('small', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('',               find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
      
      select('4.0@#$%*()^!', from: "#{bc_ele_id('python_version')}")
      
      assert_equal('large', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('display: none;', find_option_style('gpu_size', 'medium'))
      assert_equal('',               find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
      
      select('<>?/\\:;', from: "#{bc_ele_id('python_version')}")
      
      assert_equal('medium', find_value('gpu_size'))
      assert_equal('display: none;', find_option_style('gpu_size', 'tiny'))
      assert_equal('display: none;', find_option_style('gpu_size', 'small'))
      assert_equal('',               find_option_style('gpu_size', 'medium'))
      assert_equal('display: none;', find_option_style('gpu_size', 'large'))
      assert_equal('display: none;', find_option_style('gpu_size', 'super'))
    end
  end

  # NEED TO TEST MIN/MAX FOR WITH ALIASES

  test 'auto generated modules are dynamic' do
    with_modified_env({ OOD_MODULE_FILE_DIR: 'test/fixtures/modules' }) do
      visit new_batch_connect_session_context_url('sys/bc_jupyter')

      # defaults, note that intel doesn't show the default version
      assert_equal 'app_jupyter', find_value('auto_modules_app_jupyter')
      assert_equal 'intel/2021.3.0', find_value('auto_modules_intel')
      assert_equal 'owens', find_value('cluster')
      # versions not available on owens
      assert_equal 'display: none;', find_option_style('auto_modules_app_jupyter', 'app_jupyter/3.1.18')
      assert_equal 'display: none;', find_option_style('auto_modules_app_jupyter', 'app_jupyter/0.35.6')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/18.0.4')

      # select oakley and now they're available
      select('Oakley', from: bc_ele_id('cluster'))
      assert_equal 'app_jupyter', find_value('auto_modules_app_jupyter')
      assert_equal '', find_option_style('auto_modules_app_jupyter', 'app_jupyter/3.1.18')
      assert_equal '', find_option_style('auto_modules_app_jupyter', 'app_jupyter/0.35.6')

      # and lots of intel versions aren't
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/18.0.2')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/18.0.0')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/17.0.5')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/17.0.2')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/16.0.8')
      assert_equal 'display: none;', find_option_style('auto_modules_intel', 'intel/16.0.3')
    end
  end

  test 'auto modules allow hyphens' do
    with_modified_env({ OOD_MODULE_FILE_DIR: 'test/fixtures/modules' }) do
      visit new_batch_connect_session_context_url('sys/bc_jupyter')

      # defaults to the default version
      assert_equal('netcdf-serial', find_value('auto_modules_netcdf_serial'))

      select('4.3.3.1', from: bc_ele_id('auto_modules_netcdf_serial'))
      module_value = 'netcdf-serial/4.3.3.1'
      assert_equal(module_value, find_value('auto_modules_netcdf_serial'))

      # the script.sh.erb raises the message 'context.auto_modules_netcdf_serial' (note the _ in the name)
      # which should be 'netcdf-serial/4.3.3.1'
      find('#batch_connect_session_context_launch').click
      verify_bc_alert('sys/bc_jupyter', I18n.t('dashboard.batch_connect_sessions_errors_staging'), module_value)
    end
  end

  test 'auto generated modules hide hidden modules' do
    with_modified_env({ OOD_MODULE_FILE_DIR: 'test/fixtures/modules' }) do
      visit new_batch_connect_session_context_url('sys/bc_jupyter')

      # defaults, note that intel doesn't show the default version
      assert_equal 'app_jupyter', find_value('auto_modules_app_jupyter')
      assert_equal 'intel/2021.3.0', find_value('auto_modules_intel')
      assert_equal 'owens', find_value('cluster')

      # oakley has the hidden intel module 'intel/2021.4.0'
      select('Oakley', from: bc_ele_id('cluster'))

      actual_options = find_all_options('auto_modules_intel', nil).map(&:text)

      # '2021.4.0' is not listed here.
      expected_options = [
        '2021.3.0', '19.1.3', '19.0.5', '19.0.3', '18.0.4', '18.0.3', '18.0.2',
        '18.0.0', '17.0.7', '17.0.5', '17.0.2', '16.0.8', '16.0.3'
      ]
      assert_equal(expected_options, actual_options)
    end
  end

  test 'auto accounts are cluster aware' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
          - oakley
        form:
          - auto_accounts
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal 'pzs1124', find_value('auto_accounts')
      assert_equal 'owens', find_value('cluster')

      # these accounts are only on owens
      assert_equal '', find_option_style('auto_accounts', 'pas1754')
      assert_equal '', find_option_style('auto_accounts', 'pas1604')

      # pzs1124 exists on both, so it's available
      assert_equal '', find_option_style('auto_accounts', 'pzs1124')

      # pzs1124 is available on oakely, so switching clusters should keep the same value.
      select('Oakley', from: bc_ele_id('cluster'))
      assert_equal 'pzs1124', find_value('auto_accounts')

      # now these are hidden when oakley is chosen
      assert_equal 'display: none;', find_option_style('auto_accounts', 'pas1754')
      assert_equal 'display: none;', find_option_style('auto_accounts', 'pas1604')

      # pzs1124 exists on both, so it's still available
      assert_equal '', find_option_style('auto_accounts', 'pzs1124')
    end
  end

  test 'simple accounts are not dynamic but are full lists' do
    with_modified_env({ OOD_BC_SIMPLE_AUTO_ACCOUNTS: '1' }) do
      Dir.mktmpdir do |dir|
        "#{dir}/app".tap { |d| Dir.mkdir(d) }
        SysRouter.stubs(:base_path).returns(Pathname.new(dir))
        stub_sacctmgr
        stub_git("#{dir}/app")

        form = <<~HEREDOC
          ---
          cluster:
            - owens
            - oakley
          form:
            - auto_accounts
        HEREDOC

        Pathname.new("#{dir}/app/").join('form.yml').write(form)

        visit new_batch_connect_session_context_url('sys/app')

        assert_equal 'pzs1124', find_value('auto_accounts')
        assert_equal 'owens', find_value('cluster')

        # notice that there are no duplicates. These accounts are not cluster aware
        expected_accounts = ['foo-bar', 'pas1604', 'pas1754', 'pas1871', 'pas2051', 'pde0006', 'pzs0714', 'pzs0715', 'pzs1010',
                             'pzs1117', 'pzs1118', 'pzs1124', 'p_s1.71', 'p-s1.71', 'p.s1.71', 'p_s1345'].sort

        id = bc_ele_id('auto_accounts')
        actual_accounts = page.all("##{id} option").map(&:value).sort

        assert_equal expected_accounts, actual_accounts
      end
    end
  end

  test 'auto queues are cluster aware' do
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
          - oakley
        form:
          - auto_queues
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal 'batch', find_value('auto_queues')
      assert_equal 'owens', find_value('cluster')

      # just a queues that exist only on oakley
      assert_equal 'display: none;', find_option_style('auto_queues', 'serial-40core')
      assert_equal 'display: none;', find_option_style('auto_queues', 'serial-48core')
      assert_equal 'display: none;', find_option_style('auto_queues', 'gpudebug-48core')

      # systems queue is not available anywhere and thus, doesn't show up at all.
      # we have no account that can submit to it, on any cluster.
      assert_selector("##{bc_ele_id('auto_queues')} option[value='systems']", count: 0)

      # batch exists on both clusters, so switching clusters does nothing
      select('Oakley', from: bc_ele_id('cluster'))
      assert_equal 'batch', find_value('auto_queues')

      # now those oakley queues are available
      assert_equal '', find_option_style('auto_queues', 'serial-40core')
      assert_equal '', find_option_style('auto_queues', 'serial-48core')
      assert_equal '', find_option_style('auto_queues', 'gpudebug-48core')
    end
  end

  test 'check for account alias clashes between clusters when using auto_queues auto_accounts' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
          - oakley
        form:
          - auto_accounts
          - auto_queues
      HEREDOC
      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')
      accounts = find_all_options("auto_accounts", nil)
      queues = find_all_options("auto_queues", nil)
      aliases = []
      for queue in queues
        (0..accounts.size).each do |i|
          if !queue["data-alias-account#{i}"].nil?
            aliases.append([queue.value, "account#{i}", queue["data-alias-account#{i}"]])
          end
        end
      end
      err_msg_lines = []
      aliases_groupby_acct = aliases.group_by { |x| x[2] }
      aliases_groupby_acct.each do |acct, aliases_this_acct|
        pseudonyms = aliases_this_acct.map { |x| x[1] }.uniq
        if pseudonyms.size > 1
          err_msg_lines.append("account '#{acct}' has multiple different aliases: #{pseudonyms}")
        end
      end
      aliases_groupby_pseudonym = aliases.group_by { |x| x[1] }
      aliases_groupby_pseudonym.each do |pseudonym, aliases_this_pseudonym|
        accts = aliases_this_pseudonym.map { |x| x[2] }.uniq
        if accts.size > 1
          err_msg_lines.append("alias '#{pseudonym}' has multiple different accounts: #{accts}")
        end
      end
      # $stderr.puts aliases.inspect
      assert(err_msg_lines.size == 0, err_msg_lines.join("\n"))
    end
  end

  test 'auto queues are account aware' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
          - oakley
        form:
          - auto_accounts
          - auto_queues
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal 'batch', find_value('auto_queues')
      assert_equal 'owens', find_value('cluster')
      assert_equal 'pzs1124', find_value('auto_accounts')

      select('Oakley', from: bc_ele_id('cluster'))

      # condo-osumed queues are disabled, but the backfill-serial variants are.
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-cpu-40core'))
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-48core'))
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-quad'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-cpu-40core-backfill-serial'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-48core-backfill-serial'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-quad-backfill-serial'))

      # change the account to pas2051 and now it's flipped.
      # this is because pas2051 is on the condo-osumed queues' allow list and
      # on the backfill variants' deny list
      select('pas2051', from: bc_ele_id('auto_accounts'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-cpu-40core'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-48core'))
      assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-quad'))
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-cpu-40core-backfill-serial'))
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-48core-backfill-serial'))
      assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-quad-backfill-serial'))

      # Special character accounts should function the same as pas2051

      ['p_s1.71', 'p-s1.71', 'p.s1.71'].each do |acct|
        # We start by resetting back to the starting point
        select('Owens', from: bc_ele_id('cluster'))
        select('Oakley', from: bc_ele_id('cluster'))
        select(acct, from: bc_ele_id('auto_accounts'))


        
        assert_equal('', find_option_style('auto_queues', 'condo-osumed-cpu-40core'))
        assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-48core'))
        assert_equal('', find_option_style('auto_queues', 'condo-osumed-gpu-quad'))
        assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-cpu-40core-backfill-serial'))
        assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-48core-backfill-serial'))
        assert_equal('display: none;', find_option_style('auto_queues', 'condo-osumed-gpu-quad-backfill-serial'))
      end
    end
  end

  test 'auto queues qos aware' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - auto_accounts
          - auto_queues
      HEREDOC

      make_bc_app(dir, form, sacctmgr: false, scontrol: false)
      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:accounts)
                                   .returns(accounts)
      OodCore::Job::Adapters::Slurm.any_instance
                                   .stubs(:queues)
                                   .returns(queues)
      OodAppkit.stubs(:clusters).returns(OodCore::Clusters.new([owens_cluster]))

      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal('owens', find_value('cluster'))

      select('no-qos', from: bc_ele_id('auto_accounts'))
      assert_equal("", find_option_style('auto_queues', 'allow-all-deny-none'))
      assert_equal("display: none;", find_option_style('auto_queues', 'allow-qos1'))
      assert_equal("", find_option_style('auto_queues', 'deny-qos2'))
      assert_equal("display: none;", find_option_style('auto_queues', 'allow-qos1-deny-qos2'))

      select('has-qos1', from: bc_ele_id('auto_accounts'))
      assert_equal("", find_option_style('auto_queues', 'allow-all-deny-none'))
      assert_equal("", find_option_style('auto_queues', 'allow-qos1'))
      assert_equal("", find_option_style('auto_queues', 'deny-qos2'))
      assert_equal("", find_option_style('auto_queues', 'allow-qos1-deny-qos2'))

      select('has-qos2', from: bc_ele_id('auto_accounts'))
      assert_equal("", find_option_style('auto_queues', 'allow-all-deny-none'))
      assert_equal("display: none;", find_option_style('auto_queues', 'allow-qos1'))
      assert_equal("display: none;", find_option_style('auto_queues', 'deny-qos2'))
      assert_equal("display: none;", find_option_style('auto_queues', 'allow-qos1-deny-qos2'))

      select('has-qos12', from: bc_ele_id('auto_accounts'))
      assert_equal("", find_option_style('auto_queues', 'allow-all-deny-none'))
      assert_equal("", find_option_style('auto_queues', 'allow-qos1'))
      assert_equal("", find_option_style('auto_queues', 'deny-qos2'))
      assert_equal("", find_option_style('auto_queues', 'allow-qos1-deny-qos2'))
    end
  end

  test 'auto qos are dynamic' do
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
          - oakley
        form:
          - auto_qos
          - auto_accounts
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # defaults
      assert_equal 'pzs1124', find_value('auto_accounts')
      assert_equal 'owens-default', find_value('auto_qos')
      assert_equal 'owens', find_value('cluster')

      find_all_options('auto_qos', 'ruby-default').each do |option|
        assert_equal 'display: none;', option['style']
      end

      find_all_options('auto_qos', 'pitzer-default').each do |option|
        assert_equal 'display: none;', option['style']
      end

      # qos' available on owens cluster, but not with the selected account
      select('pzs0715', from: bc_ele_id('auto_accounts'))
      assert_equal 'display: none;', find_option_style('auto_qos', 'staff')
      assert_equal 'display: none;', find_option_style('auto_qos', 'phoenix')
      assert_equal 'display: none;', find_option_style('auto_qos', 'geophys')
      assert_equal 'display: none;', find_option_style('auto_qos', 'hal')
      assert_equal 'display: none;', find_option_style('auto_qos', 'gpt')

      # select the right account, and now they're available
      select('pzs1124', from: bc_ele_id('auto_accounts'))
      assert_equal '', find_option_style('auto_qos', 'staff')
      assert_equal '', find_option_style('auto_qos', 'phoenix')
      assert_equal '', find_option_style('auto_qos', 'geophys')
      assert_equal '', find_option_style('auto_qos', 'hal')
      assert_equal '', find_option_style('auto_qos', 'gpt')

      # but the value is still the same
      assert_equal 'owens-default', find_value('auto_qos')

      # change the cluster, and qos changes but account stays the same
      select('Oakley', from: bc_ele_id('cluster'))
      assert_equal 'oakley-default', find_value('auto_qos')
      assert_equal 'pzs1124', find_value('auto_accounts')
    end
  end

  test 'auto fields respond to default values' do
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
          - oakley
        form:
          - auto_qos
          - auto_accounts
          - auto_queues
        attributes:
          auto_qos:
            value: geophys
          auto_accounts:
            value: pzs1118
          auto_queues:
            value: quick
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # defaults that are different than regular defaults.
      # account would be 'pzs1124', qos would be 'owens-default'
      # and auto_queues would be 'batch'.
      assert_equal('pzs1118', find_value('auto_accounts'))
      assert_equal('geophys', find_value('auto_qos'))
      assert_equal('quick', find_value('auto_queues'))
    end
  end

  test 'auto fields with incorrect values fallback to correct defaults' do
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
          - oakley
        form:
          - auto_qos
          - auto_accounts
          - auto_queues
        attributes:
          auto_qos:
            value: wontexist
          auto_accounts:
            value: wontexist
          auto_queues:
            value: wontexist
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)

      visit new_batch_connect_session_context_url('sys/app')

      # regular defaults
      assert_equal('pzs1124', find_value('auto_accounts'))
      assert_equal('owens-default', find_value('auto_qos'))
      assert_equal('batch', find_value('auto_queues'))
    end
  end

  test 'auto_cores are cluster aware' do
    Dir.mktmpdir do |dir|
      form = <<~HEREDOC
        form:
          - auto_batch_clusters
          - auto_cores
      HEREDOC
      make_bc_app(dir, form, scontrol: false, sacctmgr: false)
      stub_sinfo
      
      visit new_batch_connect_session_context_url('sys/app')
      
      assert_equal('oakley', find_value('auto_batch_clusters'))
      assert_equal(80, find_max('auto_cores'))

      select('owens', from: bc_ele_id('auto_batch_clusters'))
      assert_equal(48, find_max('auto_cores'))
    end
  end

  test 'path_selector works' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}"
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')
      sleep 1

      # assert that all the rows in the table are real. It should be showing the files in Rails.root
      find("##{base_id}_path_selector_table").all('tbody tr') do |table_row|
        table_datas = table_row.all('td')
        row_text = table_datas[1].find('span').text
        real_file = Pathname.new(Rails.root).join(row_text)
        assert(real_file.exist?)
      end

      find('span', text: 'test').click
      assert_selector("##{base_id}_path_selector_button:not(:disabled)")
      assert_no_selector("##{base_id}_path_selector_table_spinner", visible: true)

      find("##{base_id}_path_selector_button").click

      text_field = find("##{base_id}")
      assert_equal("#{Rails.root}/test", text_field.value)
    end
  end

  test 'path_selector hides hidden files by default' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{dir}/app"
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      `mkdir -p #{dir}/app/.hidden_dir`
      `touch #{dir}/app/.hidden_file`
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')
      sleep 1

      table_rows = find("##{base_id}_path_selector_table").all('tbody tr')
      find('span', text: 'form.yml')

      # 3 things exist in the directory - but only 1 is shown
      # the other 2 are .hidden_dir and .hidden_file
      assert_equal(3, Dir.children("#{dir}/app").size)
      assert_equal(1, table_rows.size)
    end
  end

  # similar to the test above - only it's configure to show
  # the hidden file and directory.
  test 'path_selector can show hidden files' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{dir}/app"
            show_hidden: true
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      `mkdir -p #{dir}/app/.hidden_dir`
      `touch #{dir}/app/.hidden_file`
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')
      sleep 1

      table_rows = find("##{base_id}_path_selector_table").all('tbody tr')
      find('span', text: 'form.yml')
      find('span', text: '.hidden_dir')

      assert_equal(3, Dir.children("#{dir}/app").size)
      assert_equal(3, table_rows.size)

      # let's choose the hidden file just to be sure we can choose them too.
      find('span', text: '.hidden_file').click
      find("##{base_id}_path_selector_button").click

      text_field = find("##{base_id}")
      assert_equal("#{dir}/app/.hidden_file", text_field.value)
    end
  end

  test 'path_selector can hide files, only showing directories' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}"
            show_files: false
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')
      sleep 1

      # assert that all the rows in the table are real.
      # It should only be showing the directories in Rails.root (no files).
      find("##{base_id}_path_selector_table").all('tbody tr') do |table_row|
        table_datas = table_row.all('td')
        row_text = table_datas[1].find('span').text
        real_dir = Pathname.new(Rails.root).join(row_text)
        assert(real_dir.exist?)
        assert(real_dir.directory?)
      end

      find('span', text: 'test').click
      find("##{base_id}_path_selector_button:not(:disabled)").click

      text_field = find("##{base_id}")
      assert_equal("#{Rails.root}/test", text_field.value)
    end
  end

  test 'path_selector hides hidden files but not hidden directories' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{dir}/app"
            show_hidden: true
            show_files: false
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      `mkdir -p #{dir}/app/.hidden_dir`
      `mkdir -p #{dir}/app/other_dir`
      `touch #{dir}/app/.hidden_file`
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')
      sleep 1

      table_rows = find("##{base_id}_path_selector_table").all('tbody tr') do |table_row|
        table_datas = table_row.all('td')
        row_text = table_datas[1].find('span').text
        real_dir = Pathname.new("#{dir}/app").join(row_text)
        assert(real_dir.exist?)
        assert(real_dir.directory?)
      end

      # 4 things exist in the directory - but only the 2 directories are shown
      # the other 2 are form.yml and .hidden_file
      assert_equal(4, Dir.children("#{dir}/app").size, Dir.children("#{dir}/app").inspect)
      assert_equal(2, table_rows.size)

      # and we can select the hidden directory just for good measure.
      find('span', text: '.hidden_dir').click
      find("##{base_id}_path_selector_button:not(:disabled)").click

      text_field = find("##{base_id}")
      assert_equal("#{dir}/app/.hidden_dir", text_field.value)
    end
  end

  # test for bug https://github.com/OSC/ondemand/issues/3246
  test 'path selector can reselect files' do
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
        attributes:
          path:
            widget: 'path_selector'
            directory: "#{Rails.root}"
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      base_id = 'batch_connect_session_context_path'

      visit new_batch_connect_session_context_url('sys/app')
      click_on('Select Path')

      gem = find('span', exact_text: 'Gemfile')
      gem_lock = find('span', exact_text: 'Gemfile.lock')

      gem.click
      gem_lock.click
      gem.click

      find("##{base_id}_path_selector_button").click
      text_field = find("##{base_id}")
      assert_equal("#{Rails.root}/Gemfile", text_field.value)
    end
  end

  test 'path selector can relabel' do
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
        attributes:
          path:
            widget: 'path_selector'
            help: 'select a path using the button below'
            label: 'working directory'
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      base_id = 'batch_connect_session_context_path'
      input = find("##{base_id}")

      # got the new label
      label = find("label[for='#{base_id}']")
      assert_equal('working directory', label.text)

      # the input has help text sibling with correct text
      help = input.sibling('small[class="form-text text-muted"]')
      assert_equal('select a path using the button below', help.text)
    end
  end

  test 'path selector displays favorites' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      OodFilesApp.stubs(:candidate_favorite_paths).returns([
                                                             FavoritePath.new('/tmp'),
                                                             FavoritePath.new('/var')
                                                           ])
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      click_on('Select Path')

      # shows the OodFilesApp.candidate_favorite_paths favorites
      sleep 3
      favorites = get_favorites
      assert_equal(3, favorites.size)
      assert_equal(I18n.t('dashboard.home_directory'), favorites[0].text.strip)
      assert_equal('/tmp', favorites[1].text.strip)
      assert_equal('/var', favorites[2].text.strip)
    end
  end

  test 'path selector can choose new favorites' do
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
        attributes:
          path:
            widget: 'path_selector'
            favorites:
              - '/fs/ess'
              - '/fs/scratch'
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      click_on('Select Path')

      # favorites that have been configured in yml
      sleep 3
      favorites = get_favorites
      assert_equal(3, favorites.size)
      assert_equal(I18n.t('dashboard.home_directory'), favorites[0].text.strip)
      assert_equal('/fs/ess', favorites[1].text.strip)
      assert_equal('/fs/scratch', favorites[2].text.strip)
    end
  end

  test 'path selector can disable favorites' do
    Dir.mktmpdir do |dir|
      "#{dir}/app".tap { |d| Dir.mkdir(d) }
      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      OodFilesApp.stubs(:candidate_favorite_paths).returns([
                                                             FavoritePath.new('/tmp'),
                                                             FavoritePath.new('/var')
                                                           ])
      stub_scontrol
      stub_sacctmgr
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - path
        attributes:
          path:
            widget: 'path_selector'
            favorites: false
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      click_on('Select Path')

      # no favorites show up
      sleep 3
      favorites = get_favorites
      assert_equal(0, favorites.size)
    end
  end

  def get_favorites
    # For debugging flaky tests
    all('[data-favorites] a', wait: 30)
    # puts "FAVORITES: "
    # puts favorites.map{|i| i['innerHTML']}.join('')
  end

  test 'path selector favorites and errors work in every path selector on the form' do
    Dir.mktmpdir do |dir|
      favorite_dir = "#{dir}/favorite"
      FileUtils.mkdir_p(favorite_dir)
      FileUtils.touch("#{favorite_dir}/macro.java")

      with_modified_env({ OOD_ALLOWLIST_PATH: dir }) do
        form = <<~HEREDOC
          ---
          cluster:
            - owens
          form:
            - sim
            - macro
          attributes:
            sim:
              widget: 'path_selector'
              directory: '#{dir}'
              favorites:
                - '#{favorite_dir}'
                - '/'
            macro:
              widget: 'path_selector'
              directory: '#{dir}'
              favorites:
                - '#{favorite_dir}'
                - '/'
        HEREDOC

        make_bc_app(dir, form)
        visit new_batch_connect_session_context_url('sys/app')

        # Use the second path selector on the form to make sure its favorites and
        # warning aren't wired to the first one's modal.
        find("[data-bs-target='##{bc_ele_id('macro_path_selector')}']").click
        within("##{bc_ele_id('macro_path_selector')}") do
          find('[data-favorites] a', text: favorite_dir).click
          assert_selector('tr.clickable td span', text: 'macro.java')

          find('[data-favorites] a', exact_text: '/').click
          assert_selector('[data-forbidden-warning]', text: 'Permission denied')
        end
      end
    end
  end

  test 'path_selector respects allowlist' do
    Dir.mktmpdir do |dir|
      allowed_dir = "#{dir}/allowed"
      with_modified_env({ OOD_ALLOWLIST_PATH: allowed_dir }) do
        `mkdir -p #{allowed_dir}/real_directory`
        `touch #{allowed_dir}/real_file`
        `touch #{allowed_dir}/real_directory/other_real_file`
        `mkdir -p #{dir}/not_allowed`
        `touch #{dir}/not_allowed/bad_file`

        form = <<~HEREDOC
          ---
          cluster:
            - owens
          form:
            - path
          attributes:
            path:
              widget: 'path_selector'
              directory: '#{allowed_dir}/real_directory'
        HEREDOC

        make_bc_app(dir, form)
        visit new_batch_connect_session_context_url('sys/app')

        click_on 'Select Path'

        # await load
        assert_selector("##{bc_ele_id('path_path_selector_table_wrapper')}")
        # verify location
        assert_text('other_real_file')

        assert_selector('.fa-arrow-up')
        find('.fa-arrow-up').click
        assert_text('real_file')
        assert_text('real_directory')

        find('.fa-arrow-up').click
        error_text = "Permission denied: #{dir} does not have an ancestor directory specified in ALLOWLIST_PATH"
        assert_selector('[data-forbidden-warning]', text: error_text)

        # reset
        find('tr.clickable td span', text: 'real_directory').click
        assert_text('other_real_file')
        assert_selector('[data-forbidden-warning]', visible: :hidden)

        find_all('a', text: '/').first.click
        error_text_root = 'Permission denied: / does not have an ancestor directory specified in ALLOWLIST_PATH'
        assert_selector('[data-forbidden-warning]', text: error_text_root)
      end
    end
  end

  test 'launches and saves settings as a template' do
    with_modified_env({ ENABLE_NATIVE_VNC: 'true', OOD_BC_SAVED_SETTINGS: 'true' }) do
      Dir.mktmpdir do |dir|
        stub_good_launch(dir)

        visit new_batch_connect_session_context_url('sys/bc_paraview')

        fill_in(bc_ele_id('bc_num_hours'), with: 5)
        fill_in(bc_ele_id('bc_account'), with: 'abc123')
        fill_in('bc_vnc_resolution_x_field', with: '500')
        fill_in('bc_vnc_resolution_y_field', with: '600')

        check('batch_connect_session_save_template')
        fill_in('batch_connect_session_template_name', with: 'test template')

        sleep 1
        find('#batch_connect_session_context_launch').click
        sleep 1
        expected = output_fixture('user_settings/simple_bc_test.yml')
        actual = File.read("#{dir}/settings.yml")

        assert_equal(expected, actual)
      end
    end
  end

  test 'saves settings as a template' do
    with_modified_env({ ENABLE_NATIVE_VNC: 'true', OOD_BC_SAVED_SETTINGS: 'true' }) do
      Dir.mktmpdir do |dir|
        Configuration.stubs(:user_settings_file).returns(Pathname.new("#{dir}/settings.yml"))
        BatchConnect::Session.any_instance.expects(:save).never
        OodCore::Job::Adapters::Slurm.any_instance.expects(:info).never

        visit new_batch_connect_session_context_url('sys/bc_paraview')

        fill_in(bc_ele_id('bc_num_hours'), with: 5)
        fill_in(bc_ele_id('bc_account'), with: 'abc123')
        fill_in('bc_vnc_resolution_x_field', with: '500')
        fill_in('bc_vnc_resolution_y_field', with: '600')

        check('batch_connect_session_save_template')
        fill_in('batch_connect_session_template_name', with: 'test template')

        click_on('Save settings and close', wait: 30)
        sleep 2
        expected = output_fixture('user_settings/simple_bc_test.yml')
        actual = File.read("#{dir}/settings.yml")

        assert_equal(expected, actual)
      end
    end
  end

  test 'date_fields correctly initialize when empty' do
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
          - date
        attributes:
          date:
            widget: 'date_field'
      HEREDOC

      Pathname.new("#{dir}/app/").join('form.yml').write(form)
      visit new_batch_connect_session_context_url('sys/app')

      value = find('#batch_connect_session_context_date').value
      assert_equal(Date.today.to_s, value)
    end
  end

  # Using attributes like 'filter' gets confused with Enumerable api
  # by the same name. So this test ensures things like that get serialized correctly.
  # see https://github.com/OSC/ondemand/issues/3604
  test 'filter is cached correctly' do
    Dir.mktmpdir do |dir|
      # output_dir = Pathname.new("#{dir}/output").tap { |p| FileUtils.mkdir_p(p.to_s) }
      cache_file = Pathname.new("#{dir}/cache_file.json")

      SysRouter.stubs(:base_path).returns(Pathname.new(dir))
      BatchConnect::Session.any_instance.stubs(:save).returns(true)
      BatchConnect::Session.any_instance.stubs(:job_id).returns('job-id-123')
      # BatchConnect::Session.any_instance.stubs(:staged_root).returns(output_dir)
      BatchConnect::SessionContextsController.any_instance.stubs(:cache_file).returns(cache_file)
      stub_git("#{dir}/app")

      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - filter
        attributes:
          filter:
            widget: select
            options:
            - ["A"]
            - ["B"]
      HEREDOC

      Pathname.new("#{dir}/app/").tap { |p| FileUtils.mkdir_p(p) }.join('form.yml').write(form)
      visit(new_batch_connect_session_context_url('sys/app'))
      id = bc_ele_id('filter')
      value = find("##{id}").value
      assert_equal('A', value)

      select('B', from: id)
      find('#batch_connect_session_context_launch').click
      assert_current_path(batch_connect_sessions_path)

      visit(new_batch_connect_session_context_url('sys/app'))
      assert_equal('B', find("##{id}").value)
      cache_data = YAML.safe_load(File.read(cache_file.to_s)).to_h
      assert_equal({ 'cluster' => 'owens', 'filter' => 'B' }, cache_data)
    end
  end

  test 'password fields are encrypted in the cache.json' do
    Dir.mktmpdir do |dir|
      stub_good_launch(dir)
      form = <<~HEREDOC
        ---
        cluster:
          - owens
        form:
          - some_field
          - some_password_field
        attributes:
          some_password_field:
            widget: 'password_field'
      HEREDOC

      make_bc_app(dir, form)
      visit new_batch_connect_session_context_url('sys/app')

      # they're empty to begin with
      assert(find("##{bc_ele_id('some_field')}").value.empty?)
      assert(find("##{bc_ele_id('some_password_field')}").value.empty?)

      # fill in some values and submit to get the cache file to write.
      raw_password = 'abc123'
      fill_in(bc_ele_id('some_field'), with: 42)
      fill_in(bc_ele_id('some_password_field'), with: raw_password)
      find('#batch_connect_session_context_launch').click

      sleep 3
      visit new_batch_connect_session_context_url('sys/app')

      # the form has the previous values (password being plaintext).
      assert_equal('42', find("##{bc_ele_id('some_field')}").value)
      assert_equal(raw_password, find("##{bc_ele_id('some_password_field')}").value)

      cache_data = JSON.parse(File.read("#{dir}/sys_app.json"))

      # have to actually decrypt what was written as it's not deterministic.
      crypt = ActiveSupport::MessageEncryptor.new(Rails.application.secret_key_base[0..31])
      stored_password = crypt.decrypt_and_verify(cache_data['some_password_field'])

      assert_equal(cache_data['some_field'], '42')
      assert_equal(cache_data['cluster'], 'owens')
      assert_equal(raw_password, stored_password)
    end
  end
end
