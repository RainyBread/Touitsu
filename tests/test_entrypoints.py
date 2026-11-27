def test_server_module_has_no_default_app():
    import touitsu.api.server as server

    assert not hasattr(server, "app"), "importing server must not create the real app/data"
