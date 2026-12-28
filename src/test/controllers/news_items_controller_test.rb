require 'test_helper'

class NewsItemsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def setup
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.perform_deliveries = true
    ActionMailer::Base.deliveries.clear

    # Start clean: fixture users store raw passwords.
    delete_all_records

    @user = create_user!(
      first_name: 'Alice',
      last_name: 'Anderson',
      email: 'alice@example.com',
      password: 'secret',
      notify_news: false,
      isadmin: false
    )
    @subscriber = create_user!(
      first_name: 'Bob',
      last_name: 'Brown',
      email: 'bob@example.com',
      password: 'secret',
      notify_news: true,
      isadmin: false
    )
    @news_item = NewsItem.create!(message: 'Existing news', user_id: @user.id)

    sign_in_as @user
  end

  # Authorization

  test "redirects to sign_in when not signed in" do
    reset!
    get '/news', params: {}
    assert_redirected_to controller: 'home', action: 'sign_in'
  end

  # GET /news

  test "index renders paginated news" do
    get '/news', params: {}
    assert_response :success
    assert_not_nil assigns(:news_items)
    assert assigns(:news_items).include?(@news_item)
    assert_equal 1, assigns(:news_items).current_page
  end

  test "index honors the page query parameter" do
    get '/news', params: { page: 2 }
    assert_response :success
    assert_template 'index'
    assert_equal 2, assigns(:news_items).current_page
  end

  test "index renders when the page query parameter is an array" do
    get '/news', params: { page: ['1'] }

    assert_response :success
    assert_template 'index'
    assert_equal 1, assigns(:news_items).current_page
  end

  test "index renders when the page query parameter is a hash" do
    get '/news', params: { page: { x: '1' } }

    assert_response :success
    assert_template 'index'
    assert_equal 1, assigns(:news_items).current_page
  end

  # GET /news/new

  test "new renders new news_item form" do
    get '/news/new', params: {}
    assert_response :success
    assert_not_nil assigns(:news_item)
    assert assigns(:news_item).new_record?
  end

  # POST /news

  test 'create publishes news and queues one job per opted-in reader except the author' do
    @user.update!(notify_news: true)
    second = create_user!(first_name: 'Carol', last_name: 'Clark', email: 'carol@example.com', password: 'secret', notify_news: true)
    create_user!(first_name: 'David', last_name: 'Dunn', email: 'david@example.com', password: 'secret', notify_news: false)

    assert_enqueued_jobs 2, only: SubscriberNotificationJob do
      assert_difference('NewsItem.count', 1) do
        post '/news', params: { news_item: { message: 'Hello world' } }
      end
    end

    news = assigns(:news_item)
    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Nieuwtje succesvol toegevoegd.', flash[:notice]
    assert_equal @user.id, news.user_id
    assert_enqueued_with(job: SubscriberNotificationJob, args: ['NewsItem', news.id, @subscriber.id])
    assert_enqueued_with(job: SubscriberNotificationJob, args: ['NewsItem', news.id, second.id])
    assert_empty ActionMailer::Base.deliveries
  end

  test 'a queue insert failure rolls back the news and earlier queue insert' do
    create_user!(first_name: 'Carol', last_name: 'Clark', email: 'carol@example.com', password: 'secret', notify_news: true)

    assert_no_difference(['NewsItem.count', 'SolidQueue::Job.count']) do
      with_second_notification_insert_failure do
        post '/news', params: { news_item: { message: 'Rollback' } }
      end
    end

    assert_template 'new'
    assert assigns(:news_item).new_record?
    assert_equal I18n.t('flash.notifications.enqueue_failed'), flash[:error]
  end

  test "create re-renders new on validation failure" do
    assert_no_difference('NewsItem.count') do
      post '/news', params: { news_item: { message: '' } }
    end

    assert_response :success
    assert_template 'new'
    assert_includes assigns(:news_item).errors[:message], 'Een nieuwtje moet tekst bevatten'
    assert_no_enqueued_jobs only: SubscriberNotificationJob
  end

  # GET /news/:id

  test "show renders news_item with its comments" do
    NewsComment.create!(message: 'A comment', news_item_id: @news_item.id, user_id: @user.id)

    get "/news/#{@news_item.id}", params: {}

    assert_response :success
    assert_equal @news_item, assigns(:news_item)
    assert_equal 1, assigns(:news_comments).size
  end

  test "show redirects when news_item does not exist" do
    get '/news/999999', params: {}
    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Opgegeven nieuwtje is niet gevonden!', flash[:error]
  end

  # GET /news/:id/edit

  test "edit renders form for author" do
    get "/news/#{@news_item.id}/edit", params: {}
    assert_response :success
    assert_equal @news_item, assigns(:news_item)
  end

  test "edit redirects when news_item does not exist" do
    get '/news/999999/edit', params: {}
    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Opgegeven nieuwtje is niet gevonden!', flash[:error]
  end

  # PATCH /news/:id

  test "update saves valid changes" do
    patch "/news/#{@news_item.id}", params: { news_item: { message: 'Updated message' } }

    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Het nieuwtje is succesvol aangepast.', flash[:notice]
    assert_equal 'Updated message', @news_item.reload.message
  end

  test "update re-renders edit on validation failure" do
    patch "/news/#{@news_item.id}", params: { news_item: { message: '' } }

    assert_response :success
    assert_template 'edit'
    assert_includes assigns(:news_item).errors[:message], 'Een nieuwtje moet tekst bevatten'
  end

  test "update redirects when news_item does not exist" do
    patch '/news/999999', params: { news_item: { message: 'anything' } }

    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Opgegeven nieuwtje is niet gevonden!', flash[:error]
  end

  # GET /news/:id/remove

  test "remove renders confirmation for author" do
    get "/news/#{@news_item.id}/remove", params: {}
    assert_response :success
    assert_equal @news_item, assigns(:news_item)
  end

  test "remove redirects when news_item does not exist" do
    get '/news/999999/remove', params: {}
    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Opgegeven nieuwtje is niet gevonden!', flash[:error]
  end

  # DELETE /news/:id

  test "destroy deletes news_item and its comments" do
    NewsComment.create!(message: 'comment', news_item_id: @news_item.id, user_id: @user.id)

    assert_difference('NewsItem.count', -1) do
      assert_difference('NewsComment.count', -1) do
        delete "/news/#{@news_item.id}", params: { commit: 'Ja, verwijderen' }
      end
    end

    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Nieuwtje succesvol verwijderd.', flash[:notice]
  end

  test "destroy is a no-op when cancelled" do
    assert_no_difference('NewsItem.count') do
      delete "/news/#{@news_item.id}", params: { commit: 'Nee, niet verwijderen' }
    end

    assert_redirected_to controller: 'news_items', action: 'index'
  end

  test "destroy redirects when news_item does not exist" do
    delete '/news/999999', params: { commit: 'Ja, verwijderen' }
    assert_redirected_to controller: 'news_items', action: 'index'
    assert_equal 'Opgegeven nieuwtje is niet gevonden!', flash[:error]
  end
end
