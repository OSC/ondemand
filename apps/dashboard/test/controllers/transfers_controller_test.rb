# frozen_string_literal: true

require 'test_helper'

class TransfersControllerTest < ActionController::TestCase
  setup do
    OodSupport::Process.stubs(:groups_changed?).returns(false)
    @controller.stubs(:verified_request?).returns(true)
  end

  test 'cancel accepts a queued local transfer and returns its final state' do
    transfer = PosixTransfer.build(action: 'cp', files: { '/source' => '/destination' })
    transfer.save

    delete :destroy, params: { id: transfer.id }, format: :json
    assert_response :accepted

    get :show, params: { id: transfer.id }, format: :json
    assert_response :success
    state = JSON.parse(response.body)
    assert state.fetch('completed')
    assert state.fetch('cancellation_requested')
    refute state.key?('cancel_url')
    assert_equal 'Transfer canceled', state.fetch('error_summary')
  ensure
    Transfer.transfers.delete(transfer)
  end

  test 'cancel returns not found for a missing transfer' do
    delete :destroy, params: { id: 'missing' }, format: :json
    assert_response :not_found
  end

  test 'cancel rejects a completed transfer' do
    transfer = PosixTransfer.build(action: 'cp', files: {})
    transfer.save
    transfer.perform

    delete :destroy, params: { id: transfer.id }, format: :json
    assert_response :conflict
  ensure
    Transfer.transfers.delete(transfer)
  end
end
