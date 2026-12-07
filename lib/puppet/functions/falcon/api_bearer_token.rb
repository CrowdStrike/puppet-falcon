require_relative '../../puppet_x/falconapi'

# Get a Falcon API bearer token
Puppet::Functions.create_function(:'falcon::api_bearer_token') do
  # @param client_id the client id used to authenticate with the Falcon API
  # @param client_secret the client secret used to authenticate with the Falcon API
  # @param falcon_cloud the name of the cloud to use
  # @param proxy_host the proxy host to use, if any
  # @param proxy_port the proxy port to use, if any
  # @return [Sensitive] the bearer token
  # @example Calling the function
  #   falcon::api_bearer_token(Sensitive('client_id'), Sensitive('client_secret'), 'api.crowdstrike.com', undef, undef)
  #
  dispatch :api_bearer_token do
    param 'Sensitive', :client_id
    param 'Sensitive', :client_secret
    param 'String', :falcon_cloud
    optional_param 'Optional[String]', :proxy_host
    optional_param 'Optional[Integer]', :proxy_port
    return_type 'Sensitive'
  end

  def api_bearer_token(client_id, client_secret, falcon_cloud, proxy_host = nil, proxy_port = nil)
    FalconApi.new(falcon_cloud: falcon_cloud, client_id: client_id, client_secret: client_secret, proxy_host: proxy_host, proxy_port: proxy_port).bearer_token
  end
end
