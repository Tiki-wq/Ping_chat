/// Where Ping keeps its data. Empty means Firebase. To use the Oracle
/// database, put the address of your own server here, such as
/// 'wss://db.example.com/live'. See server/README.md.
const databaseServer = String.fromEnvironment('DATABASE', defaultValue: '');
