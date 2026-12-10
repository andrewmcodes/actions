class GreetingsController < ApplicationController
  def show
    render plain: Greeting.message
  end
end
