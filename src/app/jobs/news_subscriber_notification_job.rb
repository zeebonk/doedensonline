class NewsSubscriberNotificationJob < SubscriberNotificationJob
  def self.enqueue_for(news_item)
    enqueue_for_subscribers(news_item, User.where(notify_news: true))
  end

  def perform(news_item_id, recipient_id)
    news_item = NewsItem.find_by(id: news_item_id)
    deliver_to_subscriber(news_item, User.where(notify_news: true), recipient_id) do |recipient|
      Mailer.notify_new_news(recipient.email, news_item, news_item.user)
    end
  end
end
