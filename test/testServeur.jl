# Vérifier obtention de la version du serveur
version = Constellation.obtVersionServeur()
@test versionValide(version)

# Vérifier lancement du serveur sur port spécifié
Base.Filesystem.mktempdir() do dossier
    Constellation.avecServeur(port = 5002, dossier = dossier) do port, codeSecret
        @test port == 5002
        @test isa(codeSecret, String)
    end
end

# Vérifier lancement du serveur sur port libre et dossier spécifique
Base.Filesystem.mktempdir() do dossier
    Constellation.avecServeur(dossier = dossier) do port, codeSecret
        @test isa(port, Int)
        @test isa(codeSecret, String)
        UtilsTests.attendreDossierExiste(dossier)
    end
end

# Vérifier lancement du serveur et de client ensemble
UtilsTests.avecServeurEtClientTest() do client
    idCompte = Constellation.action(client, "compte.obtIdCompte")
    @test occursin("/nébuleuse/compte/orbitdb", idCompte)
end
